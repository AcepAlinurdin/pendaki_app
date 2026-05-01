# Product Requirements Document (PRD): Aplikasi Pendakian Gunung

## 1. Pendahuluan
Dokumen ini merangkum spesifikasi kebutuhan produk untuk aplikasi mobile yang dirancang khusus bagi para pendaki gunung. Pengembangan aplikasi ini akan menggunakan pendekatan *vibe coding* dengan teknologi React Native. Fokus utama aplikasi adalah fungsionalitas peta, navigasi berbasis GPS, integrasi file GPX, serta fitur pendukung kelancaran pendakian seperti daftar perlengkapan (packing list).

## 2. Tujuan Produk
* Menyediakan alat navigasi offline dan online yang andal bagi pendaki.
* Memudahkan pengguna untuk mengimpor dan mengikuti rute dari file GPX.
* Mencegah pengguna melupakan perlengkapan penting sebelum memulai pendakian melalui fitur checklist terintegrasi.

## 3. Target Pengguna
Penggemar aktivitas luar ruang dan pendaki gunung yang membutuhkan asisten digital ringan, hemat baterai, dan mudah dioperasikan di lapangan saat melakukan trekking.

## 4. Fitur Utama

### 4.1. Navigasi dan Peta (Maps & GPS)
* **Pelacakan Real-time:** Menggunakan GPS perangkat untuk menampilkan posisi pengguna saat ini secara akurat.
* **Peta Topografi & Offline Mode:** Mengunduh area peta (cache) sebelum pendakian agar tetap berfungsi tanpa koneksi internet. Sangat krusial untuk medan seperti Gunung Merbabu, Ciremai, atau Cikuray yang kerap minim sinyal.
* **Data Telemetri:** Menampilkan elevasi real-time, kecepatan, dan jarak tempuh.

### 4.2. Dukungan File GPX
* **Impor GPX:** Pengguna dapat memuat file rute dengan format `.gpx` langsung dari penyimpanan internal perangkat.
* **Visualisasi Jalur:** Menampilkan garis rute, *waypoints*, dan pos-pos pendakian (seperti lokasi sumber air atau area *camp*) di atas peta.
* **Off-Route Alert:** Peringatan visual atau getar jika pendaki menyimpang terlalu jauh dari jalur GPX yang dipilih.

### 4.3. Manajemen Perlengkapan (Packing Checklist)
* **Template Standar:** Kategori bawaan seperti tenda, logistik memasak komunal (kompor, bahan makanan), pakaian hangat, dan medis.
* **Kustomisasi:** Bisa menambah atau menghapus item bawaan sesuai dengan kebutuhan kelompok.
* **Progress Tracker:** Indikator visual persentase barang yang sudah disiapkan.

### 4.4. Fitur Tambahan
* **Prakiraan Cuaca:** Menampilkan kondisi cuaca di basecamp dan area puncak.
* **Tombol Darurat (SOS):** Format SMS otomatis berisi koordinat terakhir untuk mempermudah evakuasi.
* **Dark Mode (Hemat Baterai):** Tema gelap wajib untuk menghemat daya baterai perangkat di suhu dingin, sekaligus menjaga kenyamanan mata saat mengecek navigasi di malam hari (misalnya saat *summit attack*).

## 5. Spesifikasi Teknis (Vibe Coding Stack)

| Kategori | Teknologi / Modul Rekomendasi |
| :--- | :--- |
| **Framework Utama** | React Native (via Expo untuk kemudahan *live-preview*) |
| **Peta & Navigasi** | `react-native-maps` |
| **Parsing File GPX** | Pustaka XML parser untuk membaca format koordinat `.gpx` |
| **Penyimpanan Lokal** | `AsyncStorage` / SQLite (untuk menyimpan checklist & file GPX) |

## 6. Tahapan Pengembangan (Prompting untuk Vibe Coding)
1.  **Inisialisasi Proyek:** Instruksikan AI untuk membuat kerangka dasar aplikasi React Native dengan Expo.
2.  **Implementasi UI Dasar:** Minta AI membuat navigasi bawah (*Bottom Tabs*) dengan tab untuk Peta, Checklist, dan Pengaturan.
3.  **Integrasi Maps & GPS:** Instruksikan AI menambahkan modul `react-native-maps` dan mengaktifkan pelacakan koordinat lokasi.
4.  **Fitur Checklist:** *Prompt* AI untuk membuat daftar antarmuka yang state-nya dapat disimpan secara lokal menggunakan `AsyncStorage`.
5.  **Optimalisasi GPX:** Minta AI membuat fungsi *file picker* untuk ekstensi `.gpx`, mem-parsing data XML-nya, dan merender hasilnya sebagai garis (*Polyline*) di atas peta navigasi.
