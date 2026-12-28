"""Layanan pencocokan wajah GYMKU. Hanya dipanggil oleh backend Laravel."""
import io
import json
from pathlib import Path

import numpy as np
from fastapi import FastAPI, File, HTTPException, UploadFile
from insightface import model_zoo
from insightface.utils import face_align
from PIL import Image, ImageOps

THRESHOLD = 0.3704783767461777
# Ukuran wajah relatif terhadap sisi terpendek foto (oval di aplikasi = 0.65).
MIN_FACE = 0.35
MAX_FACE = 0.70
MAX_OFFSET = 0.18

MODEL_DIR = Path(__file__).resolve().parent / "models"

detector = model_zoo.get_model(str(MODEL_DIR / "det_500m.onnx"), providers=["CPUExecutionProvider"])
detector.prepare(ctx_id=-1, input_size=(640, 640), det_thresh=0.5)
recognizer = model_zoo.get_model(str(MODEL_DIR / "w600k_mbf.onnx"), providers=["CPUExecutionProvider"])
recognizer.prepare(ctx_id=-1)

app = FastAPI(title="GYMKU Face Service")


def normalize(v: np.ndarray) -> np.ndarray:
    norm = np.linalg.norm(v)
    if v.size != 512 or not np.isfinite(v).all() or norm <= 0:
        raise HTTPException(422, "Wajah tidak bisa diproses. Coba foto ulang.")
    return v / norm


def face_position_error(box, width: int, height: int):
    x1, y1, x2, y2 = box[:4]
    short = min(width, height)
    size = (y2 - y1) / short
    if size < MIN_FACE:
        return "Wajah terlalu jauh. Dekatkan sampai pas dengan oval."
    if size > MAX_FACE:
        return "Wajah terlalu dekat. Mundur sedikit."
    dx = ((x1 + x2) / 2 - width / 2) / short
    dy = ((y1 + y2) / 2 - height / 2) / short
    if (dx * dx + dy * dy) ** 0.5 > MAX_OFFSET:
        return "Posisikan wajah di tengah oval."
    return None


def embed(data: bytes) -> np.ndarray:
    try:
        image = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    except Exception:
        raise HTTPException(422, "File gambar tidak valid")
    frame = np.array(image)[:, :, ::-1].copy()  # RGB -> BGR

    boxes, landmarks = detector.detect(frame, max_num=0, metric="default")
    if boxes is None or len(boxes) == 0:
        raise HTTPException(422, "Wajah tidak terdeteksi")
    # Pakai wajah terbesar; orang di latar belakang diabaikan.
    heights = boxes[:, 3] - boxes[:, 1]
    main = int(np.argmax(heights))
    if sum(heights >= heights[main] * 0.6) > 1:
        raise HTTPException(422, "Terdeteksi lebih dari satu wajah")
    error = face_position_error(boxes[main], frame.shape[1], frame.shape[0])
    if error:
        raise HTTPException(422, error)

    aligned = face_align.norm_crop(frame, landmark=landmarks[main], image_size=112)
    return normalize(recognizer.get_feat(aligned).reshape(-1).astype(np.float32))


@app.get("/health")
def health():
    return {"status": "healthy"}


@app.post("/enroll")
def enroll(photos: list[UploadFile] = File(...)):
    vectors = []
    for number, photo in enumerate(photos, start=1):
        try:
            vectors.append(embed(photo.file.read()))
        except HTTPException as e:
            raise HTTPException(e.status_code, f"Foto {number}: {e.detail}")
    matrix = np.stack(vectors)
    if float((matrix @ matrix.T).min()) < THRESHOLD:
        raise HTTPException(422, "Foto-foto tidak tampak sebagai orang yang sama. Ulangi.")
    return {"embedding": normalize(matrix.mean(axis=0)).tolist()}


@app.post("/identify")
def identify(photo: UploadFile = File(...), candidates: UploadFile = File(...)):
    probe = embed(photo.file.read())
    best_id, best = None, -1.0
    for c in json.load(candidates.file):
        vector = np.asarray(c["embedding"], dtype=np.float32)
        if vector.shape != (512,):
            continue
        score = float(vector @ probe)
        if score > best:
            best_id, best = c["id"], score
    return {"matched": best >= THRESHOLD, "id": best_id, "similarity": best}