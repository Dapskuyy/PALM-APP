# deploy.md — Build & Integrasi ke Smartphone (SawitKu)

> Dokumen ini khusus untuk **build APK Flutter dan pasang/test di HP Android**
> (emulator maupun perangkat fisik) dan menyalakan backend Node.js supaya app
> di HP bisa connect ke dia. Untuk skema database & arsitektur kode, lihat
> `docs/architecture.md`. Untuk daftar dependency, lihat `docs/tech-stack.md`.

> **Status (11 Jul 2026)**: Dua bug build/network ditemukan & diperbaiki saat
> pertama kali coba build APK release:
> 1. `file_picker` 8.3.7 mengunci `compileSdk 34` di `android/build.gradle`
>    miliknya sendiri, bentrok dengan `flutter_plugin_android_lifecycle` yang
>    minta compileSdk 36+. Ada workaround lama di
>    `mobile/android/build.gradle.kts` (paksa `compileSdkVersion(36)` lewat
>    `pluginManager.withPlugin("com.android.library")`) tapi **tidak jalan**
>    karena urutan eksekusi Gradle — block `android { compileSdk 34 }` di
>    dalam script file_picker sendiri jalan SETELAH `withPlugin` fire, jadi
>    balik ke 34 lagi. Fix: pindah ke `subprojects { afterEvaluate { ... } }`
>    yang didaftarkan **sebelum** block `evaluationDependsOn(":app")` (lihat
>    komentar lengkap di file itu — kalau didaftarkan sesudahnya, project bisa
>    sudah kadung dievaluasi duluan dan Gradle throw
>    `Cannot run Project.afterEvaluate() when the project is already evaluated`).
> 2. `mobile/android/app/src/main/AndroidManifest.xml` (dipakai build
>    **release**/profile) sama sekali tidak punya `android.permission.INTERNET`
>    — permission itu cuma ada di manifest `src/debug/` bawaan Flutter (yang
>    isinya cuma untuk keperluan hot reload tooling, bukan untuk network call
>    aplikasi sendiri). Akibatnya APK release yang ke-build **tidak bisa
>    panggil backend/Supabase sama sekali**. Sudah ditambahkan ke
>    `src/main/AndroidManifest.xml` + `network_security_config.xml` baru
>    (lihat bagian Cleartext HTTP di bawah) supaya `http://` ke backend lokal
>    tidak diblokir Android 9+.
>
> Kedua fix ini sudah masuk kode. Yang di bawah adalah cara pakainya.

> **Status (11 Jul 2026) — Backend deploy ke Render**: `backend/js/server.js`
> sudah Render-ready tanpa perlu ubah kode — dia baca port dari
> `process.env.PORT || 3000` (`server.js:26`) dan `npm start` sudah ada di
> `package.json`. Upload dokumen sertifikat juga sudah pakai
> `multer({ ... })` **memory storage** yang langsung diteruskan ke Supabase
> Storage (`storageService.js`), bukan disimpan ke disk lokal — jadi aman dari
> ephemeral filesystem Render (file lokal hilang tiap redeploy/restart, tapi
> project ini tidak pernah menyimpan ke disk lokal). Lihat bagian 1b di bawah
> untuk langkah deploy-nya.

---

## 1. Menyalakan Backend

Ada dua cara: jalankan **lokal** di komputer (untuk development harian, HP
harus satu WiFi dengan komputer), atau deploy ke **Render** (bisa diakses dari
mana saja, tidak perlu satu jaringan — direkomendasikan untuk demo/testing di
HP sungguhan).

### 1a. Lokal (development)

```bash
cd backend
npm install          # sekali saja / setiap kali package.json berubah
npm run dev          # nodemon, auto-restart saat file berubah
# atau: npm start     # tanpa nodemon, untuk simulasi produksi
```

Pastikan `backend/.env` sudah lengkap (lihat `docs/tech-stack.md` bagian
Environment Variables) — `PORT`, `JWT_SECRET`, `SUPABASE_URL`,
`SUPABASE_SERVICE_KEY`, `GEMINI_API_KEY`, `GMAIL_USER`,
`GMAIL_APP_PASSWORD`. Server default jalan di port `3000`.

### 1b. Deploy ke Render (production/demo)

1. Push repo ke GitHub (Render deploy dari Git repo, bukan upload file manual).
2. Di [render.com](https://render.com) → **New +** → **Web Service** → connect
   repo ini.
3. Karena backend ada di subfolder, bukan di root repo, isi:
   - **Root Directory**: `backend`
   - **Runtime**: Node
   - **Build Command**: `npm install`
   - **Start Command**: `npm start`
4. Tambahkan environment variables di tab **Environment** (samakan dengan isi
   `backend/.env` lokal, TAPI **jangan** set `PORT` manual — Render inject
   `PORT` sendiri secara otomatis dan `server.js` sudah baca dari situ):
   - `JWT_SECRET`
   - `SUPABASE_URL`
   - `SUPABASE_SERVICE_KEY`
   - `GEMINI_API_KEY`
   - `GMAIL_USER`
   - `GMAIL_APP_PASSWORD`
5. Deploy. Render kasih URL publik bentuk
   `https://<nama-service>.onrender.com` — ini yang dipakai sebagai `kBaseUrl`
   (lihat bagian 2).

> ⚠️ **Free tier Render "spin down" saat idle** (±15 menit tanpa request) —
> request pertama setelah idle bisa makan waktu 30–60 detik untuk "bangun"
> (cold start) sebelum merespons. Ini **normal**, bukan bug — kalau demo app
> tiba-tiba kelihatan "loading lama"/gagal di percobaan pertama, coba lagi
> setelah beberapa detik. Kalau butuh selalu-nyala tanpa cold start, perlu
> upgrade ke paid plan Render.

Skema database harus sudah dijalankan di Supabase SQL Editor
(`backend/db/schema.sql` untuk setup baru, atau migration terkait untuk update
skema lama) — lihat catatan versi skema di `docs/architecture.md`. Ini
berlaku sama baik backend jalan lokal maupun di Render (keduanya connect ke
Supabase cloud yang sama).

---

## 2. Konfigurasi Alamat Backend di Flutter

`mobile/lib/config.dart`:

```dart
// Android emulator: 10.0.2.2 → host localhost
// Physical device: ganti dengan IP komputer Anda
const String kBaseUrl = 'http://10.0.2.2:3000';
```

| Target | Nilai `kBaseUrl` |
|---|---|
| Backend di Render (**direkomendasikan** — jalan di mana saja, tidak perlu satu WiFi) | `https://<nama-service>.onrender.com` (tanpa `:3000` — Render sudah handle port 443/TLS sendiri) |
| Emulator Android + backend lokal | `http://10.0.2.2:3000` (sudah default, jangan diubah) |
| HP fisik + backend lokal, satu WiFi dengan komputer | `http://<IP-LAN-komputer>:3000`, misal `http://192.168.1.5:3000` |
| HP fisik + backend lokal, beda jaringan (data seluler, WiFi lain) | Tidak bisa — pakai opsi Render di atas, atau HP & komputer harus satu jaringan |

Cara cek IP LAN komputer (hanya perlu untuk opsi backend lokal):

```powershell
ipconfig            # cari "IPv4 Address" di adapter WiFi yang aktif
```

> **Ini nilai konstanta yang di-compile ke APK** — kalau ganti, wajib
> `flutter clean` dulu baru build ulang, hot reload/restart saja tidak cukup
> untuk build release/profile (constant di-inline saat compile).

---

## 3. Cleartext HTTP (`http://`, bukan `https://`)

**Kalau `kBaseUrl` sudah diarahkan ke Render (`https://...`), bagian ini bisa
dilewati** — Render otomatis kasih HTTPS, jadi tidak kena blokir cleartext
sama sekali. Bagian ini hanya relevan kalau masih pakai backend **lokal**
(`http://10.0.2.2:3000` atau `http://<IP-LAN>:3000`).

Android 9+ (targetSdk 28+, project ini targetSdk 36) **memblokir cleartext
HTTP secara default** — tanpa exception, semua panggilan `http://` ke backend
lokal akan gagal dengan `SocketException`/handshake error di HP (biasanya
baru kelihatan di build release/profile, karena manifest debug Flutter
kadang menyamarkan gejalanya saat development).

Fix yang sudah diterapkan: `mobile/android/app/src/main/res/xml/network_security_config.xml`
mengizinkan cleartext untuk semua domain (base-config), direferensikan dari
`AndroidManifest.xml` lewat `android:networkSecurityConfig`. Ini **sengaja
longgar** karena satu-satunya pemanggil `http://` di app ini adalah backend
Node.js sendiri (bukan sumber pihak ketiga sembarangan) — panggilan
`https://` ke Supabase/Render tidak terpengaruh oleh config ini sama sekali.

> ⚠️ **Sebelum submit ke Play Store**: kalau `kBaseUrl` sudah 100% pindah ke
> Render (`https://...`) dan tidak lagi butuh mode backend lokal, perketat
> `network_security_config.xml` (`cleartextTrafficPermitted="false"`) atau
> hapus filenya sekalian — tidak ada alasan lagi untuk cleartext longgar di
> app yang beredar ke publik.

---

## 4. Build APK

Dari folder `mobile/`:

```bash
# Debug — untuk development sehari-hari, ada assert/logging, lebih lambat
flutter build apk --debug

# Release — dioptimasi (tree-shaking icon, dll), lebih cepat & kecil
flutter build apk --release
```

Output:
- Debug: `mobile/build/app/outputs/flutter-apk/app-debug.apk`
- Release: `mobile/build/app/outputs/flutter-apk/app-release.apk`

> **Signing**: `mobile/android/app/build.gradle.kts` saat ini set
> `buildTypes.release.signingConfig = signingConfigs.getByName("debug")` —
> APK release ditandatangani pakai **debug keystore bawaan**. Ini cukup untuk
> install & test di HP sendiri, **tidak sah untuk upload ke Google Play**
> (Play Console akan tolak APK/AAB yang ditandatangani debug key). Kalau nanti
> perlu upload ke Play Store, buat keystore rilis sendiri (`keytool`) dan
> update `signingConfigs` — ini pekerjaan terpisah, belum dikerjakan di sini.

---

## 5. Pasang ke HP

### Opsi A — Emulator/HP lewat `flutter run` (langsung, dengan hot reload)

```bash
flutter devices        # pastikan device/emulator terdeteksi
flutter run             # pilih device kalau lebih dari satu terdeteksi
flutter run -d <device-id>
```

### Opsi B — Install APK yang sudah di-build (adb)

```bash
adb devices                                              # pastikan HP/emulator kelihatan
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

- `-r` = reinstall/replace kalau app dengan `applicationId` yang sama
  (`com.example.palm_app`) sudah terpasang.
- HP fisik: aktifkan **USB debugging** dulu (Settings → About Phone → ketuk
  "Build Number" 7x untuk buka Developer Options → aktifkan USB Debugging),
  colok USB, pilih "Allow" di prompt otorisasi USB debugging di layar HP.

### Opsi C — Kirim APK manual (tanpa adb/USB)

Copy `app-release.apk` ke HP (WhatsApp/email/Google Drive/kabel data biasa),
buka file-nya di HP → izinkan "Install from unknown sources" saat diminta →
install seperti APK biasa.

---

## 6. Checklist Sebelum Bilang "Bisa Dipakai di HP"

- [ ] Backend bisa diakses dari HP: kalau pakai Render, buka
      `https://<nama-service>.onrender.com` dari browser HP (tunggu cold
      start kalau baru idle); kalau lokal, pastikan HP satu jaringan WiFi
      dan `http://<IP>:3000` merespons dari browser HP
- [ ] `kBaseUrl` di `mobile/lib/config.dart` sudah diarahkan ke target yang
      benar (URL Render, atau IP LAN kalau testing lokal — bukan `10.0.2.2`
      untuk HP fisik, bukan `localhost`)
- [ ] `flutter clean` dijalankan setelah ganti `kBaseUrl` sebelum build ulang
- [ ] Coba login sebagai masing-masing role (Pemilik, Mandor, Admin) minimal
      sekali di HP sungguhan, bukan cuma emulator
- [ ] Coba matikan WiFi/data di HP saat di layar input timbangan Mandor —
      pastikan alur offline-first (antrian lokal, banner offline) tetap
      jalan sesuai Aturan Wajib #10
- [ ] Kalau ganti versi `file_picker` atau plugin Android lain di masa depan
      dan muncul error AAR metadata compileSdk lagi — cek dulu apakah plugin
      versi baru sudah fix compileSdk-nya sendiri sebelum menambah workaround
      baru di `build.gradle.kts`
