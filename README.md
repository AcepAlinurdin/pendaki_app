# ⛰️ Jejak — Aplikasi Pendaki Gunung

Aplikasi mobile Flutter untuk pendaki gunung: peta topografi, pelacakan GPS, dan perekaman jejak pendakian.

Aplikasi ini bernama **Jejak** (lihat `pubspec.yaml`).

## Fitur Utama

- **Peta topografi offline:** peta MapLibre/Leaflet dengan gaya topografi (`assets/map-style.json`, `assets/topo-style.json`) dan data gunung (`assets/mountains.json`).
- **Pelacakan GPS:** pencatatan posisi dan rute pendakian, disimpan sebagai file GPX (contoh: `Gunung Gede-Pangrango.gpx`).
- **Kompas dan sensor:** kompas digital dan pembacaan sensor perangkat.
- **Catatan pendakian:** layar dan layanan untuk mengelola data pendakian (`lib/src/screens`, `lib/src/services`).
- **Dokumen perencanaan:** PRD aplikasi pendakian tersedia di `PRD_Aplikasi_Pendakian_VibeCoding.md`, beserta riset di folder `riset/`.

## Tech Stack

- Flutter 3.12, Dart
- MapLibre GL, Leaflet (peta), Geolocator (GPS), flutter_compass, sensors_plus
- Dio (HTTP), shared_preferences, path_provider
- image_picker, file_selector, gal, screenshot, ffmpeg_kit

## Cara Menjalankan

```bash
flutter pub get
flutter run
```

Pilih emulator atau perangkat yang tersedia saat menjalankan `flutter run`.
