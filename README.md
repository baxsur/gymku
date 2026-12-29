# di postgree
create database gymku 

# di backend .env
# rubah db password menyesuaikan password postgree
DB_PASSWORD=

# jalankan 3 terminal
# Terminal 1, dari folder face_service
virtualenv venv
venv\Scripts\activate.bat
pip install -r requirements.txt
python.exe -m uvicorn app:app --host 127.0.0.1 --port 8001

# Terminal 2, dari folder backend
# digunakan untuk membuat tabel kosongan
php artisan migrate
# jalankan untuk memasukkan data dummy bila baru pertama kali membuat database 
php artisan db:seed
# jalankan untuk reset tabel dan memasukkan data dummy ke database
php artisan migrate:fresh --seed
php artisan serve

# Terminal 3, dari folder member
flutter pub get
flutter run --dart-define=API_URL=http://127.0.0.1:8000/api
# run dengan chrome (tes tampilan tanpa harus build apk/web)
flutter run -d chrome --dart-define=API_URL=http://127.0.0.1:8000/api

# build web
flutter build web --release --base-href /app/ --dart-define=API_URL=https://confusing-goggles-jukebox.ngrok-free.dev/api
# Buka gymku-main\backend\public.
# Buat folder baru bernama app.
# Buka gymku-main\build\web, pilih semua isinya (Ctrl+A), lalu salin (Ctrl+C).
# Tempel (Ctrl+V) ke dalam folder app tadi.

# build apk
flutter build apk --release --dart-define=API_URL=https://confusing-goggles-jukebox.ngrok-free.dev/api                  
# build/app/outputs/flutter-apk/"letak file apk"