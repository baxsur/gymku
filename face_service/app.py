"""Layanan pencocokan wajah GYMKU. Hanya dipanggil oleh backend Laravel.

Alur sama dengan camera_test.py tim data science:
deteksi (det_500m) -> alignment -> embedding MobileFaceNet (w600k_mbf)
-> normalisasi L2 -> cosine similarity -> ambang batas.
Tidak menyimpan apa pun; data wajah ada di database Laravel.

Jalankan: uvicorn app:app --host 127.0.0.1 --port 8001
"""
import io
import json
from pathlib import Path

import numpy as np
from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from insightface import model_zoo
from insightface.utils import face_align
from PIL import Image, ImageOps

THRESHOLD = 0.3704783767461777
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


def embed(data: bytes) -> np.ndarray:
    try:
        image = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    except Exception:
        raise HTTPException(422, "File gambar tidak valid")
    frame = np.array(image)[:, :, ::-1].copy()  # RGB -> BGR

    boxes, landmarks = detector.detect(frame, max_num=0, metric="default")
    if boxes is None or len(boxes) == 0:
        raise HTTPException(422, "Wajah tidak terdeteksi")
    if len(boxes) > 1:
        raise HTTPException(422, "Terdeteksi lebih dari satu wajah")

    aligned = face_align.norm_crop(frame, landmark=landmarks[0], image_size=112)
    return normalize(recognizer.get_feat(aligned).reshape(-1).astype(np.float32))


@app.get("/health")
def health():
    return {"status": "healthy"}


@app.post("/enroll")
def enroll(photos: list[UploadFile] = File(...)):
    """Rata-rata embedding beberapa foto orang yang sama."""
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
def identify(photo: UploadFile = File(...), candidates: str = Form(...)):
    """candidates = JSON [{"id": 1, "embedding": [...512 angka]}]."""
    probe = embed(photo.file.read())
    best_id, best = None, -1.0
    for c in json.loads(candidates):
        vector = np.asarray(c["embedding"], dtype=np.float32)
        if vector.shape != (512,):
            continue
        score = float(vector @ probe)
        if score > best:
            best_id, best = c["id"], score
    return {"matched": best >= THRESHOLD, "id": best_id, "similarity": best}
