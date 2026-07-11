# PALM — Add-on Sertifikat Tanah v1.0
### Pelengkap PRD v3.0 Koperasi Edition

> Dokumen ini memperkuat sistem manajemen kepemilikan lahan di PALM.
> Sertifikat tanah adalah **basis legal koperasi** — tanpa validasi sertifikat
> yang benar, koperasi tidak bisa mengajukan kredit ke bank, tidak bisa akses
> program PSR pemerintah, dan berisiko konflik hukum.
>
> **Status implementasi (11 Jul 2026)**: Sudah diimplementasikan penuh — lihat
> `docs/architecture.md` bagian "Add-on Sertifikat Tanah" untuk daftar file/endpoint
> aktual. Dokumen ini tetap jadi rujukan spesifikasi bisnis & skema asli.

---

## Daftar Isi

1. [Konteks & Urgensi](#1-konteks--urgensi)
2. [Jenis Sertifikat Lahan Sawit](#2-jenis-sertifikat-lahan-sawit)
3. [Skema Database Tambahan](#3-skema-database-tambahan)
4. [Functional Requirements](#4-functional-requirements)
5. [Workflow Verifikasi](#5-workflow-verifikasi)
6. [Dataset Dummy](#6-dataset-dummy)
7. [Checklist Implementasi](#7-checklist-implementasi)

---

## 1. Konteks & Urgensi

### 1.1 Kenapa Sertifikat Krusial untuk Koperasi Sawit

Koperasi kelapa sawit swadaya tidak bisa berjalan tanpa sistem validasi kepemilikan lahan yang solid. Ada 5 alasan utama:

**a. Kelayakan Anggota Koperasi**
Koperasi hanya boleh menerima anggota dengan lahan yang statusnya jelas. Menerima lahan sengketa/ilegal bisa menyeret koperasi ke masalah hukum.

**b. Syarat Kredit Bank**
Bank (BRI, Mandiri, dll) hanya mencairkan kredit replanting kalau ada sertifikat yang bisa dijadikan agunan. Nilai kredit dihitung dari valuasi lahan × faktor jaminan.

**c. Program Peremajaan Sawit Rakyat (PSR)**
BPDPKS memberikan subsidi **Rp 60 juta/ha** untuk replanting sawit rakyat. Syarat mutlak: sertifikat SHM atau HGU aktif + STDB (Surat Tanda Daftar Budidaya) + tidak dalam kawasan hutan/gambut lindung.

**d. Traceability ke PT**
PT sawit yang bersertifikat RSPO/ISPO wajib traceable — mereka harus tahu TBS berasal dari lahan legal. Koperasi jadi bottleneck: harus bisa buktikan legalitas semua anggota.

**e. Konflik Warisan (Sangat Sering di Indonesia)**
Sawit sering diwariskan tanpa balik nama sertifikat. Satu keluarga besar → banyak klaim → sengketa. Koperasi harus punya sistem yang melacak status kepemilikan aktual.

### 1.2 Risiko Kalau Tidak Ditangani

```
Sertifikat Bermasalah →
  ├── Anggota tidak dapat kredit replanting
  ├── Koperasi kehilangan hak subsidi PSR
  ├── PT menolak beli TBS (tidak traceable)
  ├── Konflik warisan berlarut-larut
  └── Reputasi koperasi rusak
```

---

## 2. Jenis Sertifikat Lahan Sawit

### 2.1 Sertifikat Legal Formal

| Jenis | Kepanjangan | Karakteristik | Status di PALM |
|---|---|---|---|
| **SHM** | Sertifikat Hak Milik | Paling kuat, kepemilikan mutlak tanpa batas waktu | ✅ Ideal untuk anggota koperasi |
| **HGU** | Hak Guna Usaha | Untuk perkebunan besar >25 ha, berlaku 35 tahun, bisa diperpanjang | ✅ Umum untuk lahan warisan besar |
| **HGB** | Hak Guna Bangunan | Jarang untuk sawit, biasanya untuk bangunan | ⚠️ Jarang digunakan |

### 2.2 Dokumen Pra-Sertifikat / Sementara

| Jenis | Kepanjangan | Status | Aksi Koperasi |
|---|---|---|---|
| **SKT** | Surat Keterangan Tanah | Bukan sertifikat resmi, dari kepala desa | ⚠️ Bantu proses ke SHM |
| **Girik/Petok D** | Warisan tradisional | Bukti kepemilikan lama, belum di BPN | ⚠️ Bantu proses konversi |
| **AJB** | Akta Jual Beli | Bukti transaksi, belum tentu sudah balik nama | ⚠️ Perlu proses balik nama |

### 2.3 Dokumen Wajib Pendukung

| Jenis | Kepanjangan | Wajib untuk |
|---|---|---|
| **STDB** | Surat Tanda Daftar Budidaya | Petani sawit swadaya (wajib!) |
| **SPPL** | Surat Pernyataan Pengelolaan Lingkungan | Aspek lingkungan lahan |
| **NIB** | Nomor Induk Berusaha | Perizinan usaha koperasi |

---

## 3. Skema Database Tambahan

> **Implementasi aktual**: `backend/db/migration_005_sertifikat.sql` (juga sudah digabung
> ke `backend/db/schema.sql` v5). Perbedaan kecil dari draf awal di bawah: kolom
> ditambahkan langsung ke tabel `lahan` yang sudah ada (bukan `ALTER` terpisah untuk semua
> kolom), plus kolom baru `status_lahan` (`kosong`/`ditanam`) dan `riwayat_terkunci` yang
> tidak ada di draf awal — ditambahkan untuk menangani kasus lahan yang belum ditanam
> (FR-baru, lihat catatan implementasi) dan FR-S33.

### 3.1 Update Kolom di Tabel `lahan`

```sql
-- migration_005_sertifikat.sql
-- Jalankan di Supabase SQL Editor setelah migration_003_agronomi.sql

ALTER TABLE lahan
  ADD COLUMN IF NOT EXISTS jenis_sertifikat        TEXT CHECK (jenis_sertifikat IN (
                              'SHM', 'HGU', 'HGB', 'SKT', 'Girik', 'AJB', 'Belum ada'
                            )) DEFAULT 'Belum ada',
  ADD COLUMN IF NOT EXISTS nama_pemilik_sertifikat TEXT,   -- bisa beda dengan user!
  ADD COLUMN IF NOT EXISTS tanggal_terbit          DATE,
  ADD COLUMN IF NOT EXISTS masa_berlaku_sampai     DATE,   -- untuk HGU (35 tahun)
  ADD COLUMN IF NOT EXISTS punya_stdb              BOOLEAN DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS nomor_stdb              TEXT,
  ADD COLUMN IF NOT EXISTS koordinat_lat           NUMERIC(10,7),   -- GPS untuk cross-check
  ADD COLUMN IF NOT EXISTS koordinat_lng           NUMERIC(10,7),
  ADD COLUMN IF NOT EXISTS status_verifikasi       TEXT CHECK (status_verifikasi IN (
                              'pending', 'verified', 'ditolak', 'perlu_perbaikan'
                            )) DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS verifikasi_catatan      TEXT,
  ADD COLUMN IF NOT EXISTS verified_by             INTEGER REFERENCES users(id),
  ADD COLUMN IF NOT EXISTS verified_at             TIMESTAMPTZ;
```

### 3.2 Tabel Baru: `dokumen_sertifikat`

Menyimpan file scan/foto sertifikat dan dokumen pendukung.

```sql
CREATE TABLE IF NOT EXISTS dokumen_sertifikat (
  id                SERIAL PRIMARY KEY,
  lahan_id          INTEGER NOT NULL REFERENCES lahan(id) ON DELETE CASCADE,
  jenis_dokumen     TEXT NOT NULL CHECK (jenis_dokumen IN (
                      'sertifikat_utama', 'stdb', 'sppl', 'ajb',
                      'akta_waris', 'ktp_pemilik', 'peta_lahan', 'lainnya'
                    )),
  nama_file         TEXT NOT NULL,
  storage_path      TEXT NOT NULL,          -- path di Supabase Storage
  ukuran_kb         INTEGER,
  mime_type         TEXT,                    -- image/jpeg, application/pdf
  uploaded_by       INTEGER REFERENCES users(id),
  uploaded_at       TIMESTAMPTZ DEFAULT NOW(),
  catatan           TEXT
);

CREATE INDEX idx_dokumen_lahan ON dokumen_sertifikat(lahan_id);
```

### 3.3 Tabel Baru: `riwayat_kepemilikan`

Melacak pengalihan kepemilikan (warisan, jual-beli).

```sql
CREATE TABLE IF NOT EXISTS riwayat_kepemilikan (
  id                    SERIAL PRIMARY KEY,
  lahan_id              INTEGER NOT NULL REFERENCES lahan(id),
  pemilik_sebelumnya    TEXT NOT NULL,       -- nama pemilik lama
  pemilik_sekarang      TEXT NOT NULL,       -- nama pemilik baru
  pemilik_id_baru       INTEGER REFERENCES users(id),
  jenis_pengalihan      TEXT NOT NULL CHECK (jenis_pengalihan IN (
                          'warisan', 'jual_beli', 'hibah', 'balik_nama_awal'
                        )),
  tanggal_pengalihan    DATE NOT NULL,
  nomor_akta            TEXT,                 -- nomor AJB atau akta waris
  notaris               TEXT,                 -- notaris yang mengesahkan
  catatan               TEXT,
  divalidasi_koperasi   BOOLEAN DEFAULT FALSE,
  validated_by          INTEGER REFERENCES users(id),
  validated_at          TIMESTAMPTZ,
  created_at            TIMESTAMPTZ DEFAULT NOW()
);
```

### 3.4 Tabel Baru: `alert_sertifikat`

Sistem peringatan otomatis untuk sertifikat bermasalah.

```sql
CREATE TABLE IF NOT EXISTS alert_sertifikat (
  id                SERIAL PRIMARY KEY,
  lahan_id          INTEGER NOT NULL REFERENCES lahan(id),
  jenis_alert       TEXT NOT NULL CHECK (jenis_alert IN (
                      'hgu_akan_expired',       -- HGU expire dalam 1-2 tahun
                      'sertifikat_expired',      -- HGU sudah expired
                      'belum_ada_sertifikat',    -- Cuma SKT/Girik
                      'belum_ada_stdb',          -- Wajib untuk swadaya
                      'nama_tidak_cocok',        -- Nama user ≠ nama sertifikat
                      'sengketa',                -- Ada laporan sengketa
                      'perlu_verifikasi_ulang'
                    )),
  tingkat_urgensi   TEXT CHECK (tingkat_urgensi IN ('rendah','sedang','tinggi','kritis')),
  pesan             TEXT NOT NULL,
  ditangani         BOOLEAN DEFAULT FALSE,
  created_at        TIMESTAMPTZ DEFAULT NOW(),
  resolved_at       TIMESTAMPTZ,
  resolved_by       INTEGER REFERENCES users(id)
);

CREATE INDEX idx_alert_lahan ON alert_sertifikat(lahan_id, ditangani);
```

### 3.5 View: `lahan_dengan_status_sertifikat`

View yang menggabungkan semua info sertifikat untuk dashboard admin.

```sql
CREATE OR REPLACE VIEW lahan_dengan_status_sertifikat AS
SELECT
  l.id,
  l.pemilik_id,
  l.nama                    AS nama_lahan,
  l.luas_ha,
  l.jenis_sertifikat,
  l.nomor_sertifikat,
  l.nama_pemilik_sertifikat,
  l.status_verifikasi,
  l.punya_stdb,

  -- Nama pemilik di sistem
  (SELECT full_name FROM users WHERE id = l.pemilik_id) AS nama_user,

  -- Apakah nama cocok?
  CASE
    WHEN l.nama_pemilik_sertifikat IS NULL THEN NULL
    WHEN LOWER(TRIM(l.nama_pemilik_sertifikat)) =
         LOWER(TRIM((SELECT full_name FROM users WHERE id = l.pemilik_id)))
    THEN TRUE
    ELSE FALSE
  END                        AS nama_cocok,

  -- Status HGU
  CASE
    WHEN l.jenis_sertifikat = 'HGU' AND l.masa_berlaku_sampai < CURRENT_DATE
      THEN 'expired'
    WHEN l.jenis_sertifikat = 'HGU' AND l.masa_berlaku_sampai < CURRENT_DATE + INTERVAL '2 years'
      THEN 'akan_expired'
    WHEN l.jenis_sertifikat = 'HGU'
      THEN 'aktif'
    ELSE NULL
  END                        AS status_hgu,

  -- Jumlah alert aktif
  (SELECT COUNT(*) FROM alert_sertifikat
   WHERE lahan_id = l.id AND ditangani = FALSE)
                             AS jumlah_alert_aktif,

  -- Jumlah dokumen ter-upload
  (SELECT COUNT(*) FROM dokumen_sertifikat WHERE lahan_id = l.id)
                             AS jumlah_dokumen,

  -- Skor kelayakan (untuk sortir prioritas admin)
  (
    CASE WHEN l.status_verifikasi = 'verified' THEN 40 ELSE 0 END +
    CASE WHEN l.jenis_sertifikat IN ('SHM','HGU') THEN 30 ELSE 0 END +
    CASE WHEN l.punya_stdb = TRUE THEN 20 ELSE 0 END +
    CASE WHEN l.koordinat_lat IS NOT NULL THEN 10 ELSE 0 END
  )                          AS skor_kelayakan

FROM lahan l
WHERE l.is_active = TRUE;
```

---

## 4. Functional Requirements

### 4.1 FR — Data Sertifikat (Pemilik Kebun)

| FR ID | Actor | Sistem harus… | MoSCoW |
|---|---|---|---|
| FR-S01 | Pemilik | Memungkinkan input data sertifikat saat mendaftarkan lahan: jenis, nomor, nama pemilik di sertifikat, tanggal terbit | M |
| FR-S02 | Pemilik | Memungkinkan input masa berlaku khusus untuk HGU (35 tahun, bisa diperpanjang) | M |
| FR-S03 | Pemilik | Memungkinkan input STDB: apakah punya, nomor STDB | M |
| FR-S04 | Pemilik | Memungkinkan upload foto/scan dokumen: sertifikat utama, STDB, KTP, peta lahan | M |
| FR-S05 | Pemilik | Memungkinkan input koordinat GPS lahan (manual atau auto dari HP) | S |
| FR-S06 | Pemilik | Menampilkan status verifikasi sertifikatnya: pending/verified/ditolak/perlu_perbaikan | M |
| FR-S07 | Pemilik | Menerima notifikasi kalau ada alert dari admin (HGU expire, nama tidak cocok, dll) | S |
| FR-S00 | Pemilik | Menandai lahan sebagai **kosong (belum ditanam)** saat registrasi — kalau kosong, tahun tanam tidak diminta; kalau sudah ditanam, tahun tanam wajib | M |

### 4.2 FR — Verifikasi Sertifikat (Admin Koperasi)

| FR ID | Actor | Sistem harus… | MoSCoW |
|---|---|---|---|
| FR-S10 | Admin | Menampilkan daftar semua lahan anggota dengan status verifikasi sertifikat | M |
| FR-S11 | Admin | Menampilkan skor kelayakan per lahan (SHM/HGU + STDB + dokumen lengkap + koordinat GPS) | M |
| FR-S12 | Admin | Memungkinkan filter lahan: pending verifikasi, belum ada STDB, HGU akan expired, nama tidak cocok | M |
| FR-S13 | Admin | Membuka detail lahan → lihat semua dokumen yang di-upload → set status: verified/ditolak/perlu_perbaikan dengan catatan | M |
| FR-S14 | Admin | Kirim catatan ke Pemilik kalau perlu perbaikan dokumen | M |
| FR-S15 | Admin | Melihat riwayat kepemilikan lahan (warisan, jual beli) dengan validasi akta | S |
| FR-S16 | Admin | Menandai kepemilikan sebagai "divalidasi koperasi" setelah dokumen lengkap | S |
| FR-S17 | Admin | Ekspor daftar lahan yang **layak untuk pengajuan kredit bank** (SHM/HGU + STDB + verified) | M |
| FR-S18 | Admin | Ekspor daftar lahan yang **layak untuk program PSR BPDPKS** (SHM/HGU + STDB + bukan hutan lindung) | M |

### 4.3 FR — Alert Sistem Otomatis

| FR ID | Actor | Sistem harus… | MoSCoW |
|---|---|---|---|
| FR-S20 | Sistem | Otomatis buat alert **hgu_akan_expired** kalau HGU expire dalam <2 tahun | M |
| FR-S21 | Sistem | Otomatis buat alert **sertifikat_expired** kalau HGU sudah lewat masa berlaku | M |
| FR-S22 | Sistem | Otomatis buat alert **belum_ada_sertifikat** kalau lahan cuma punya SKT/Girik >6 bulan | S |
| FR-S23 | Sistem | Otomatis buat alert **belum_ada_stdb** untuk lahan sawit swadaya tanpa STDB | M |
| FR-S24 | Sistem | Otomatis buat alert **nama_tidak_cocok** kalau nama pemilik di sertifikat ≠ nama user (kemungkinan warisan tidak diurus) | M |
| FR-S25 | Sistem | Kirim notifikasi ke Admin Koperasi setiap hari kalau ada alert baru | S |
| FR-S26 | Sistem | Menampilkan badge merah di dashboard admin untuk lahan dengan alert kritis | M |

### 4.4 FR — Riwayat Kepemilikan (Warisan & Jual Beli)

| FR ID | Actor | Sistem harus… | MoSCoW |
|---|---|---|---|
| FR-S30 | Pemilik | Memungkinkan input riwayat pengalihan lahan: warisan, jual beli, hibah, balik nama | S |
| FR-S31 | Pemilik | Upload akta pendukung (akta waris, AJB, notaris) | S |
| FR-S32 | Admin | Memvalidasi riwayat pengalihan berdasarkan dokumen yang di-upload | S |
| FR-S33 | Sistem | Mengunci lahan (tidak bisa diproses untuk kredit/PSR) sampai riwayat kepemilikan divalidasi | S |

---

## 5. Workflow Verifikasi

### 5.1 Workflow Pemilik — Input Sertifikat Baru

```
1. Pemilik daftar lahan baru
   │
   ▼
2. Form data lahan:
   - Nama lahan, kode, luas
   - Status: sudah ditanam / masih kosong
   - (Kalau sudah ditanam) Tahun tanam
   - Nomor sertifikat
   - Jenis: SHM / HGU / HGB / SKT / Girik / AJB / Belum ada
   - Nama pemilik di sertifikat (bisa beda dengan user)
   - Tanggal terbit
   - (Jika HGU) Masa berlaku sampai
   - Punya STDB? Nomor STDB
   - Koordinat GPS (opsional, auto-detect atau manual)
   │
   ▼
3. Upload dokumen:
   - Scan sertifikat utama (wajib)
   - Scan STDB (jika ada)
   - Peta lahan (jika ada)
   │
   ▼
4. Sistem set status_verifikasi = 'pending'
   Notifikasi ke Admin Koperasi
   │
   ▼
5. Menunggu verifikasi admin
```

### 5.2 Workflow Admin — Verifikasi Sertifikat

```
1. Admin buka dashboard koperasi → menu "Verifikasi Sertifikat"
   │
   ▼
2. Lihat daftar pending verifikasi (default filter)
   Klik salah satu lahan
   │
   ▼
3. Detail lahan tampil:
   - Data yang diinput pemilik
   - Preview semua dokumen yang di-upload
   - Skor kelayakan otomatis
   - Alert yang di-generate sistem (nama tidak cocok, dll)
   │
   ▼
4. Admin cek:
   ✓ Nomor sertifikat sesuai foto?
   ✓ Nama pemilik cocok dengan KTP user?
   ✓ Ada STDB (wajib untuk swadaya)?
   ✓ Kalau HGU, masih aktif?
   │
   ├── SEMUA OK
   │     ▼
   │   Set status = 'verified'
   │   Isi tanggal & user yang verifikasi
   │   Notifikasi ke pemilik: "Sertifikat terverifikasi ✓"
   │
   ├── ADA MASALAH RINGAN
   │     ▼
   │   Set status = 'perlu_perbaikan'
   │   Kirim catatan: "Foto STDB kurang jelas, tolong upload ulang"
   │   Notifikasi ke pemilik
   │
   └── BERMASALAH SERIUS
         ▼
       Set status = 'ditolak'
       Kirim catatan: "Sertifikat sudah expired dan nama tidak cocok"
       Pemilik harus urus dulu sebelum bisa jadi anggota koperasi
```

### 5.3 Workflow Sistem — Alert Otomatis

```
Cron job harian (00:00 WIB)
   │
   ▼
Untuk setiap lahan is_active = TRUE:
   │
   ├── Cek HGU expire?
   │   IF jenis='HGU' AND masa_berlaku_sampai < NOW() + 2 tahun
   │      → Buat alert 'hgu_akan_expired'
   │   IF jenis='HGU' AND masa_berlaku_sampai < NOW()
   │      → Buat alert 'sertifikat_expired' (kritis)
   │
   ├── Cek belum ada sertifikat resmi?
   │   IF jenis IN ('SKT','Girik') AND terdaftar >6 bulan
   │      → Buat alert 'belum_ada_sertifikat'
   │
   ├── Cek STDB?
   │   IF punya_stdb = FALSE
   │      → Buat alert 'belum_ada_stdb'
   │
   └── Cek nama cocok?
       IF nama_pemilik_sertifikat ≠ user.full_name
          → Buat alert 'nama_tidak_cocok'
   │
   ▼
Kirim summary notification ke admin:
"5 alert baru hari ini: 2 HGU akan expire, 3 belum ada STDB"
```

### 5.4 Workflow Ekspor untuk Program Bank/PSR

```
Admin buka menu "Ekspor Program"
   │
   ├── "Lahan Layak Kredit Bank"
   │     Filter otomatis:
   │     - status_verifikasi = 'verified'
   │     - jenis_sertifikat IN ('SHM','HGU')
   │     - (HGU) masa_berlaku_sampai > NOW() + 5 tahun
   │     - punya_stdb = TRUE
   │     - jumlah_alert_aktif = 0
   │     │
   │     ▼
   │   Ekspor Excel: nama pemilik, nomor sertifikat, luas, valuasi
   │
   └── "Lahan Layak PSR BPDPKS"
         Filter otomatis:
         - Sama seperti kredit bank +
         - Usia pohon >20 tahun (butuh replanting)
         - Bukan dalam kawasan hutan lindung
         │
         ▼
       Ekspor Excel + PDF untuk pengajuan ke BPDPKS
```

---

## 6. Dataset Dummy

### 6.1 Contoh Data Anggota Koperasi

```markdown
=== ANGGOTA 1: Pak Budi Santoso (LAYAK KREDIT) ===
Lahan A - Blok Timur
- Nomor sertifikat: HGU-2015-0045
- Jenis: HGU
- Nama pemilik di sertifikat: Budi Santoso ✓ cocok dengan user
- Tanggal terbit: 2015-03-15
- Masa berlaku sampai: 2050-03-15 (25 tahun lagi ✓ aman)
- Punya STDB: Ya, nomor STDB-KAL-2016-0234
- Koordinat GPS: -0.8234, 111.6543
- Status verifikasi: verified ✓
- Skor kelayakan: 100/100 ✅ LAYAK PROGRAM PSR & KREDIT BANK
- Alert aktif: 0
```

```markdown
=== ANGGOTA 2: Pak Iman (PERLU PERBAIKAN) ===
Lahan B - Blok Utara
- Nomor sertifikat: SHM-2003-0128
- Jenis: SHM ✓ paling kuat
- Nama pemilik di sertifikat: Sukarman (ayah) ⚠️ tidak cocok dengan Iman
- Tanggal terbit: 2003-08-22
- Masa berlaku: tidak terbatas (SHM)
- Punya STDB: TIDAK ⚠️
- Koordinat GPS: belum diinput
- Status verifikasi: perlu_perbaikan
- Skor kelayakan: 45/100 ⚠️
- Alert aktif:
  1. [SEDANG] Nama pemilik sertifikat tidak cocok - kemungkinan warisan
     belum diurus balik nama
  2. [TINGGI] Belum ada STDB - wajib untuk sawit swadaya

Catatan admin: "Pak Iman, tolong urus akta waris dulu ke notaris
lalu proses balik nama SHM. Sambil itu, daftarkan STDB ke Dinas."
```

```markdown
=== ANGGOTA 3: Pak Rahmad (KRITIS - HGU EXPIRED) ===
Lahan C - Blok Selatan
- Nomor sertifikat: HGU-1990-0089
- Jenis: HGU
- Nama pemilik di sertifikat: Rahmad Hidayat ✓ cocok
- Tanggal terbit: 1990-06-10
- Masa berlaku sampai: 2025-06-10 ⚠️ SUDAH EXPIRED
- Punya STDB: Ya, nomor STDB-KAL-2018-0567
- Koordinat GPS: -0.8456, 111.7123
- Status verifikasi: pending
- Skor kelayakan: 30/100 🚨
- Alert aktif:
  1. [KRITIS] HGU sudah expired sejak Juni 2025 - segera perpanjangan
  2. [KRITIS] Lahan tidak bisa dijadikan agunan sampai perpanjangan selesai

Catatan admin: "Pak Rahmad, HGU sudah expired 6 bulan lalu.
Segera ke BPN untuk perpanjangan. Sementara belum bisa diikutkan
program kredit atau PSR."
```

```markdown
=== ANGGOTA 4: Pak Joko (BELUM LENGKAP) ===
Lahan D - Blok Barat
- Nomor sertifikat: SKT-DESA-2019-0034
- Jenis: SKT (Surat Keterangan Tanah dari kepala desa)
- Nama pemilik di sertifikat: Joko Susilo ✓ cocok
- Tanggal terbit: 2019-11-20
- Masa berlaku: tidak berlaku (bukan sertifikat resmi)
- Punya STDB: TIDAK
- Koordinat GPS: belum diinput
- Status verifikasi: perlu_perbaikan
- Skor kelayakan: 20/100 ⚠️
- Alert aktif:
  1. [TINGGI] Belum ada sertifikat resmi (masih SKT dari desa)
  2. [TINGGI] Belum ada STDB
  3. [SEDANG] Koordinat GPS belum diinput

Catatan admin: "Pak Joko, koperasi akan bantu proses pengajuan
sertifikat SHM ke BPN. Butuh: SKT asli, KTP, KK, bukti bayar PBB
5 tahun terakhir, saksi 2 orang tetangga."
```

### 6.2 Contoh Query untuk Dashboard Admin

**Query 1: Lahan siap program PSR BPDPKS**
```sql
SELECT
  l.nama_lahan,
  u.full_name AS nama_pemilik,
  l.luas_ha,
  l.jenis_sertifikat,
  l.nomor_sertifikat,
  (EXTRACT(YEAR FROM NOW()) - l.tahun_tanam) AS usia_pohon
FROM lahan_dengan_status_sertifikat l
JOIN users u ON u.id = l.pemilik_id
WHERE l.status_verifikasi = 'verified'
  AND l.jenis_sertifikat IN ('SHM', 'HGU')
  AND l.punya_stdb = TRUE
  AND l.jumlah_alert_aktif = 0
  AND (EXTRACT(YEAR FROM NOW()) - l.tahun_tanam) >= 20
ORDER BY usia_pohon DESC;
```

**Query 2: Lahan bermasalah butuh perhatian admin**
```sql
SELECT
  l.nama_lahan,
  u.full_name,
  l.jenis_sertifikat,
  l.skor_kelayakan,
  l.jumlah_alert_aktif,
  STRING_AGG(a.pesan, '; ') AS daftar_alert
FROM lahan_dengan_status_sertifikat l
JOIN users u ON u.id = l.pemilik_id
LEFT JOIN alert_sertifikat a ON a.lahan_id = l.id AND a.ditangani = FALSE
WHERE l.skor_kelayakan < 60
GROUP BY l.id, l.nama_lahan, u.full_name, l.jenis_sertifikat,
         l.skor_kelayakan, l.jumlah_alert_aktif
ORDER BY l.skor_kelayakan ASC;
```

### 6.3 Contoh Pesan Alert untuk AI

Untuk feed ke AI chatbot admin sebagai context:

```markdown
STATUS SERTIFIKAT ANGGOTA KOPERASI (bulan ini):

Total anggota aktif: 87
Total lahan terdaftar: 143 lahan (3.400 ha)

Distribusi jenis sertifikat:
- SHM: 78 lahan (54.5%) ✓ ideal
- HGU: 42 lahan (29.4%) - 8 akan expired dalam 2 tahun
- SKT/Girik: 18 lahan (12.6%) ⚠️ perlu bantuan pengurusan
- AJB/Belum ada: 5 lahan (3.5%) ⚠️

Status verifikasi:
- Verified: 98 lahan (68.5%) ✓
- Pending: 27 lahan (18.9%) - antre verifikasi admin
- Perlu perbaikan: 15 lahan (10.5%)
- Ditolak: 3 lahan (2.1%) - dokumen bermasalah

Alert aktif:
- 8 HGU akan expired dalam 2 tahun
- 3 HGU sudah expired
- 22 lahan belum punya STDB
- 12 nama pemilik tidak cocok dengan user

Lahan yang layak program bank/PSR: 65 lahan (2.100 ha)
Estimasi kredit yang bisa diajukan: Rp 52 miliar
Estimasi subsidi PSR yang bisa diakses: Rp 1.26 miliar (untuk 21 ha replanting)

Rekomendasi kebijakan:
1. Prioritas: bantu 3 anggota dengan HGU expired ke BPN
2. Fasilitasi pengurusan STDB kolektif untuk 22 anggota
3. Bantuan hukum untuk 12 anggota dengan warisan belum diurus
```

---

## 7. Checklist Implementasi

### 7.1 Fase 1 — Database & Backend

- [x] Jalankan `migration_005_sertifikat.sql` di Supabase SQL Editor
- [ ] Buat bucket Storage di Supabase: `dokumen-sertifikat` (private) — **manual, belum
      otomatis**: buat via Supabase Studio → Storage → New bucket, uncheck "Public bucket"
- [ ] Set RLS policy Storage: hanya pemilik lahan & admin yang bisa akses — **tidak
      dipakai**, akses dokumen ditegakkan di `sertifikatController.js` (backend service-role
      key), konsisten dengan keputusan "Auth & RLS TIDAK dipakai" di `docs/tech-stack.md`
- [x] Buat endpoint `/api/lahan/:id/dokumen` (POST upload, GET list, DELETE)
- [x] Buat endpoint `/api/lahan/:id/riwayat` (POST, GET)
- [x] Buat endpoint `/api/admin/lahan-sertifikat` (GET list + GET detail)
- [x] Buat endpoint `/api/admin/lahan-sertifikat/:id/verifikasi` (POST)
- [x] Buat endpoint `/api/admin/lahan-alert` (GET all alerts) + PATCH selesai
- [x] Buat endpoint `/api/admin/ekspor/kredit-bank` (GET CSV)
- [x] Buat endpoint `/api/admin/ekspor/psr` (GET CSV)

### 7.2 Fase 2 — Cron Job Alert

- [x] Buat function di backend: `checkSertifikatAlerts()` (`backend/js/sertifikatAlertJob.js`)
- [x] Setup cron (`node-cron`) — daily 00:00 WIB, di `backend/js/server.js`
- [ ] Test dengan data dummy: harus generate 4 jenis alert — **manual test, belum ada
      automated test**
- [ ] Setup notifikasi email/push ke admin saat ada alert baru — **belum**, cron hanya
      menulis ke tabel `alert_sertifikat` + `console.log`, admin cek lewat app

### 7.3 Fase 3 — Flutter Pemilik

- [x] Update form tambah lahan: field baru (jenis, tanggal terbit, status lahan
      kosong/ditanam, dll) — `LahanFormScreen`
- [x] Screen upload dokumen dengan preview — `DokumenSertifikatScreen`
- [x] Screen "Status Sertifikat Saya" dengan badge status — badge di `KelolaLahanScreen` +
      catatan admin ditampilkan langsung di card lahan (tidak ada screen detail terpisah)
- [ ] Notifikasi kalau ada catatan admin — **belum ada push notification**, saat ini hanya
      tampil pasif di `KelolaLahanScreen` (perlu refresh manual)

### 7.4 Fase 4 — Dashboard Admin (mobile, bukan web)

> Draf awal menyebut "web dashboard admin" — diputuskan tetap satu app Flutter yang sama
> (konsisten dengan `AdminDashboardScreen` yang sudah ada), bukan panel web terpisah.

- [x] Menu "Verifikasi Sertifikat" dengan filter status — `AdminVerifikasiScreen`
- [x] Detail view: tombol approve/reject/perlu perbaikan — `AdminLahanDetailScreen`
- [x] Menu "Alert Sertifikat" — `AdminAlertScreen` (belum ada sorting manual by urgensi di
      UI, tapi backend sudah urut urgensi)
- [x] Menu "Ekspor Program" — `AdminEksporScreen` (CSV ditampilkan + copy clipboard, bukan
      file download — mobile tidak punya file system writer di stack ini)
- [ ] Widget ringkasan status sertifikat di dashboard utama admin — **belum**, saat ini
      harus buka menu terpisah

### 7.5 Fase 5 — Integrasi AI

- [x] Tambahkan status sertifikat ke context system prompt AI admin (`chatbotController.js`)
- [x] AI bisa jawab pertanyaan berbasis context sertifikat yang di-generate
- [ ] AI rekomendasi kebijakan berbasis distribusi sertifikat — context sudah tersedia,
      belum ada prompt khusus yang menuntun format rekomendasi terstruktur

---

## Catatan Penting

**Storage untuk dokumen sertifikat**

Semua foto/scan dokumen disimpan di **Supabase Storage** bucket `dokumen-sertifikat` dengan
akses privat (bucket non-public). Backend mengambil/menulis lewat service-role key
(`storageService.js`) dan membuat signed URL (kadaluarsa 1 jam) untuk preview — bukan lewat
RLS Storage policy, karena proyek ini tidak memakai Supabase Auth/RLS sama sekali (lihat
`docs/tech-stack.md`).

Contoh struktur path:
```
dokumen-sertifikat/
  ├── lahan_123/
  │   ├── sertifikat_utama_1720000000000_scan.jpg
  │   ├── stdb_1720000000001_stdb.pdf
  │   └── ktp_pemilik_1720000000002_ktp.jpg
  └── lahan_456/
      └── ...
```

**Privasi & Keamanan**

Data sertifikat = data sensitif. Wajib:
- HTTPS wajib untuk semua endpoint
- Enkripsi at-rest di Supabase Storage
- Retention policy: dokumen ditolak → hapus dalam 30 hari (**belum diimplementasikan** —
  saat ini hanya owner yang bisa hapus manual sebelum status `verified`)
- Compliance dengan UU PDP (Perlindungan Data Pribadi)

**Kolaborasi dengan Otoritas**

Untuk verifikasi silang, koperasi bisa integrasi dengan:
- **BPN** — cek keaslian sertifikat via nomor
- **Dinas Perkebunan** — cek STDB terdaftar
- **Kementan** — cek data anggota program PSR

Integrasi ini di luar scope MVP tapi arsitekturnya sudah siap.
