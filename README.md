# 🏋️ GymKu

**GymKu** adalah aplikasi manajemen gym yang menggunakan Flutter sebagai frontend, Laravel sebagai backend, PostgreSQL sebagai database, dan Python untuk layanan face recognition.

---

## 🛠️ Teknologi yang Digunakan

| Teknologi | Kegunaan |
|-----------|----------|
| Flutter | Aplikasi frontend (Web & Android) |
| Laravel | Backend REST API |
| PostgreSQL | Database |
| Python | Face Recognition Service |
| Uvicorn | Server Python ASGI |

---

## 📋 Persiapan Awal

Pastikan seluruh kebutuhan proyek sudah terinstal:

- Flutter SDK
- PHP & Composer
- PostgreSQL
- Python & pip
- Virtualenv

---

## 🗄️ 1. Konfigurasi Database

### Membuat Database PostgreSQL

Buka PostgreSQL melalui pgAdmin atau terminal `psql`, kemudian jalankan:

```sql
CREATE DATABASE gymku;
```

### Konfigurasi Backend

Buka file `.env` pada folder `backend`.

Sesuaikan konfigurasi database dengan PostgreSQL lokal:

```env
DB_CONNECTION=pgsql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_DATABASE=gymku
DB_USERNAME=postgres
DB_PASSWORD=your_postgresql_password
```

> ⚠️ **Penting:** Ganti `your_postgresql_password` dengan password PostgreSQL milik Anda. Jangan mengunggah file `.env` yang berisi password ke GitHub.

---

## 🚀 2. Menjalankan Aplikasi

Untuk menjalankan GymKu secara lokal, gunakan **3 terminal terpisah**.

### 🔹 Terminal 1: Face Recognition Service

Masuk ke folder `face_service`:

```bash
cd face_service
```

Buat virtual environment:

```cmd
virtualenv venv
```

Aktifkan virtual environment:

```cmd
venv\Scripts\activate.bat
```

Instal seluruh dependency Python:

```bash
pip install -r requirements.txt
```

Jalankan server Face Recognition:

```bash
python.exe -m uvicorn app:app --host 127.0.0.1 --port 8001
```

**Alamat server:**

```text
http://127.0.0.1:8001
```

---

### 🔹 Terminal 2: Laravel Backend

Masuk ke folder `backend`:

```bash
cd backend
```

#### Migrasi Database

Membuat tabel database:

```bash
php artisan migrate
```

#### Database Seeder

Memasukkan data dummy ke database:

```bash
php artisan db:seed
```

#### Reset Database (Opsional)

Menghapus seluruh tabel, membuat ulang tabel, dan memasukkan data dummy:

```bash
php artisan migrate:fresh --seed
```

> ⚠️ **Peringatan:** Perintah `migrate:fresh` akan menghapus seluruh tabel beserta datanya. Gunakan hanya jika memang ingin mereset database.

#### Menjalankan Laravel

```bash
php artisan serve
```

**Alamat backend:**

```text
http://127.0.0.1:8000
```

**Base URL API:**

```text
http://127.0.0.1:8000/api
```

---

### 🔹 Terminal 3: Flutter Frontend

Masuk ke folder `member`:

```bash
cd member
```

Instal dependency Flutter:

```bash
flutter pub get
```

#### Menjalankan Flutter

```bash
flutter run --dart-define=API_URL=http://127.0.0.1:8000/api
```

#### Menjalankan Flutter di Chrome

Untuk menguji tampilan aplikasi tanpa perlu membuat APK atau build Web:

```bash
flutter run -d chrome --dart-define=API_URL=http://127.0.0.1:8000/api
```

> 💡 **Tips:** Gunakan mode Chrome untuk pengembangan dan pengujian tampilan aplikasi.

---

## 🌐 3. Build Flutter Web

Build Flutter Web dalam mode release:

```bash
flutter build web --release --base-href /app/ --dart-define=API_URL=https://confusing-goggles-jukebox.ngrok-free.dev/api
```

> **Catatan:** Sesuaikan `API_URL` dengan alamat backend yang aktif dan dapat diakses oleh pengguna aplikasi.

### 📂 Menyalin Hasil Build ke Laravel

Setelah proses build selesai, salin seluruh isi folder hasil build ke direktori publik Laravel.

**Folder sumber:**

```text
build/web/
```

**Folder tujuan:**

```text
backend/public/app/
```

### Metode 1: Manual

1. Buka folder `gymku-main/backend/public`.
2. Buat folder baru bernama `app`.
3. Buka folder hasil build Flutter Web.
4. Pilih seluruh file menggunakan `Ctrl + A`.
5. Salin menggunakan `Ctrl + C`.
6. Tempel ke folder `backend/public/app` menggunakan `Ctrl + V`.

### Metode 2: Menggunakan CMD (Direkomendasikan)

Jalankan perintah berikut dari direktori utama proyek, dengan asumsi folder `build` dan `backend` berada di lokasi tersebut:

```cmd
xcopy /E /I /Y build\web backend\public\app
```

**Penjelasan perintah:**

| Parameter | Fungsi |
|-----------|--------|
| `xcopy` | Menyalin file dan folder |
| `/E` | Menyalin seluruh subfolder, termasuk folder kosong |
| `/I` | Menganggap tujuan sebagai direktori |
| `/Y` | Menimpa file tanpa meminta konfirmasi |

Jika berhasil, CMD akan menampilkan pesan seperti:

```text
40 File(s) copied
```

> ✅ **Berhasil!** File Flutter Web telah disalin ke direktori publik Laravel.

---

## 📱 4. Build APK Android

Untuk menghasilkan APK Android dalam mode release, jalankan:

```bash
flutter build apk --release --dart-define=API_URL=https://confusing-goggles-jukebox.ngrok-free.dev/api
```

Setelah proses build berhasil, file APK dapat ditemukan di:

```text
build/app/outputs/flutter-apk/app-release.apk
```

> 📌 **Catatan:** Jalankan perintah build dari direktori proyek Flutter dan sesuaikan `API_URL` dengan alamat backend yang dapat diakses perangkat Android.

---

## 📁 5. Struktur Direktori Proyek

Berikut gambaran struktur direktori GymKu:

```text
gymku-main/
│
├── backend/                  # Laravel REST API
│   ├── app/
│   ├── database/
│   ├── public/
│   │   └── app/              # Hasil build Flutter Web
│   ├── routes/
│   └── .env
│
├── face_service/             # Python Face Recognition
│   ├── app.py
│   ├── requirements.txt
│   └── venv/
│
└── member/                   # Flutter Frontend
    ├── android/
    ├── lib/
    ├── web/
    ├── pubspec.yaml
    └── build/
```

> Struktur di atas merupakan gambaran umum. Sesuaikan dengan struktur direktori proyek sebenarnya.

---

## ⚠️ 6. Troubleshooting

### Database Tidak Terhubung

Pastikan:
- PostgreSQL sudah berjalan.
- Database `gymku` sudah dibuat.
- Username dan password pada `.env` sudah benar.
- Konfigurasi database menggunakan `pgsql`.

### Flutter Tidak Terhubung ke API

Pastikan:
- Laravel berjalan pada port `8000`.
- Alamat `API_URL` sudah sesuai.
- Backend dapat diakses dari perangkat yang menjalankan Flutter.
- Konfigurasi CORS sudah sesuai untuk Flutter Web.

### Face Recognition Tidak Berjalan

Pastikan:
- Virtual environment Python sudah aktif.
- Dependency pada `requirements.txt` sudah terinstal.
- Server Uvicorn berjalan pada port `8001`.

---

## 📝 Catatan Penting

1. Jalankan ketiga service pada terminal terpisah.
2. Pastikan PostgreSQL aktif sebelum menjalankan backend.
3. Jangan mengunggah password atau file `.env` ke repository publik.
4. Gunakan alamat API yang sesuai untuk pengembangan dan deployment.
5. Lakukan build ulang setelah melakukan perubahan pada aplikasi Flutter.

---

## 📄 Lisensi

Informasi lisensi dapat ditambahkan sesuai ketentuan proyek GymKu.