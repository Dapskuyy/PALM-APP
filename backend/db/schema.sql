-- Jalankan SQL ini di Supabase SQL Editor
-- v2: model upah borongan per ha (lihat migration_002_borongan_per_ha.sql untuk changelog)
-- v3: verifikasi email saat daftar + ganti/lupa password via PIN 6 digit
-- v4: modul agronomi — pupuk, kondisi pohon, hama, cuaca (lihat migration_003_agronomi.sql)
-- v5: sertifikat tanah + status lahan kosong/ditanam (lihat migration_005_sertifikat.sql)

CREATE TABLE IF NOT EXISTS users (
  id                 SERIAL PRIMARY KEY,
  username           TEXT    NOT NULL UNIQUE,
  full_name          TEXT    NOT NULL,
  password           TEXT    NOT NULL,
  role               TEXT    NOT NULL CHECK(role IN ('admin','owner','mandor')),
  email              TEXT    UNIQUE,
  email_verified_at  TIMESTAMPTZ,
  created_at         TIMESTAMPTZ DEFAULT NOW()
);

-- Retrofit aman jika tabel users sudah ada dari sebelum kolom ini ditambahkan
ALTER TABLE users ADD COLUMN IF NOT EXISTS full_name TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS email TEXT UNIQUE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS email_verified_at TIMESTAMPTZ;

-- Kode OTP 6 digit untuk verifikasi email & reset/ganti password (di-hash, tidak disimpan plain text)
CREATE TABLE IF NOT EXISTS email_otps (
  id             SERIAL PRIMARY KEY,
  user_id        INTEGER NOT NULL REFERENCES users(id),
  pin_hash       TEXT    NOT NULL,
  purpose        TEXT    NOT NULL CHECK (purpose IN ('verify_email', 'reset_password')),
  expires_at     TIMESTAMPTZ NOT NULL,
  consumed_at    TIMESTAMPTZ,
  attempt_count  INTEGER NOT NULL DEFAULT 0,
  created_at     TIMESTAMPTZ DEFAULT NOW()
);

-- Lahan (klaster) milik Pemilik Kebun
-- tahun_tanam & nomor_sertifikat nullable: lahan kosong (belum ditanam) belum
-- punya umur pohon, dan lahan tanpa sertifikat resmi belum punya nomor.
-- Lihat CHECK constraint lahan_status_tahun_tanam_check di bawah (migration_005).
CREATE TABLE IF NOT EXISTS lahan (
  id                        SERIAL PRIMARY KEY,
  pemilik_id                INTEGER NOT NULL REFERENCES users(id),
  nama                      TEXT NOT NULL,
  kode                      TEXT NOT NULL,
  luas_ha                   NUMERIC(6,2) NOT NULL,
  nomor_sertifikat          TEXT UNIQUE,
  tahun_tanam               INTEGER,
  target_panen_kg_per_bulan NUMERIC(10,2),
  lokasi_desa               TEXT,
  is_active                 BOOLEAN DEFAULT TRUE,
  created_at                TIMESTAMPTZ DEFAULT NOW(),

  -- v5: status kepemilikan & sertifikat (lihat migration_005_sertifikat.sql)
  status_lahan              TEXT NOT NULL DEFAULT 'ditanam'
                             CHECK (status_lahan IN ('kosong', 'ditanam')),
  jenis_sertifikat          TEXT DEFAULT 'Belum ada' CHECK (jenis_sertifikat IN (
                              'SHM', 'HGU', 'HGB', 'SKT', 'Girik', 'AJB', 'Belum ada'
                            )),
  nama_pemilik_sertifikat   TEXT,   -- bisa beda dengan user (warisan blm balik nama)
  tanggal_terbit            DATE,
  masa_berlaku_sampai       DATE,   -- untuk HGU (35 tahun)
  punya_stdb                BOOLEAN NOT NULL DEFAULT FALSE,
  nomor_stdb                TEXT,
  koordinat_lat             NUMERIC(10,7),
  koordinat_lng             NUMERIC(10,7),
  status_verifikasi         TEXT NOT NULL DEFAULT 'pending' CHECK (status_verifikasi IN (
                              'pending', 'verified', 'ditolak', 'perlu_perbaikan'
                            )),
  verifikasi_catatan        TEXT,
  verified_by               INTEGER REFERENCES users(id),
  verified_at               TIMESTAMPTZ,
  riwayat_terkunci          BOOLEAN NOT NULL DEFAULT FALSE,

  UNIQUE (pemilik_id, kode),
  CONSTRAINT lahan_status_tahun_tanam_check CHECK (
    (status_lahan = 'kosong' AND tahun_tanam IS NULL)
    OR (status_lahan = 'ditanam' AND tahun_tanam IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_lahan_status_verifikasi ON lahan(status_verifikasi);

-- Penugasan Mandor ke Lahan (many-to-many, dengan approval)
CREATE TABLE IF NOT EXISTS lahan_mandor (
  id          SERIAL PRIMARY KEY,
  lahan_id    INTEGER NOT NULL REFERENCES lahan(id),
  mandor_id   INTEGER NOT NULL REFERENCES users(id),
  status      TEXT NOT NULL DEFAULT 'approved' CHECK (status IN ('pending', 'approved', 'revoked')),
  created_at  TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE (lahan_id, mandor_id)
);

-- Harga TBS/kg dari PT — dasar nilai jual, TERPISAH dari upah
CREATE TABLE IF NOT EXISTS harga_tbs (
  id              SERIAL PRIMARY KEY,
  harga_per_kg    NUMERIC(10,0) NOT NULL CHECK (harga_per_kg > 0),
  berlaku_dari    DATE NOT NULL,
  berlaku_sampai  DATE,
  set_oleh        INTEGER REFERENCES users(id),
  created_at      TIMESTAMPTZ DEFAULT NOW()
);

-- Tarif borongan per ha — dasar upah pekerja & mandor (BUKAN per kg)
CREATE TABLE IF NOT EXISTS tarif_borongan (
  id                    SERIAL PRIMARY KEY,
  lahan_id              INTEGER REFERENCES lahan(id), -- NULL = tarif global (fallback)
  tarif_pekerja_per_ha  NUMERIC(10,0) NOT NULL CHECK (tarif_pekerja_per_ha > 0),
  tarif_mandor_per_ha   NUMERIC(10,0) NOT NULL CHECK (tarif_mandor_per_ha > 0),
  berlaku_dari          DATE NOT NULL,
  set_oleh              INTEGER REFERENCES users(id),
  created_at            TIMESTAMPTZ DEFAULT NOW()
);

-- Pekerja / pemanen per lahan
CREATE TABLE IF NOT EXISTS pekerja (
  id            SERIAL PRIMARY KEY,
  lahan_id      INTEGER NOT NULL REFERENCES lahan(id),
  mandor_id     INTEGER REFERENCES users(id),
  full_name     TEXT NOT NULL,
  kode_pekerja  TEXT,
  role          TEXT DEFAULT 'pemanen' CHECK (role IN ('pemanen', 'supir')),
  is_active     BOOLEAN DEFAULT TRUE,
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- Sesi Panen (header per lahan per hari)
CREATE TABLE IF NOT EXISTS sesi_panen (
  id                    SERIAL PRIMARY KEY,
  lahan_id              INTEGER NOT NULL REFERENCES lahan(id),
  mandor_id             INTEGER NOT NULL REFERENCES users(id),
  tanggal_panen         DATE NOT NULL,
  berat_bruto_kg        NUMERIC(10,2) NOT NULL,
  berat_tara_kg         NUMERIC(10,2) NOT NULL,
  berat_bersih_kg       NUMERIC(10,2) GENERATED ALWAYS AS (berat_bruto_kg - berat_tara_kg) STORED,
  harga_per_kg          NUMERIC(10,0) NOT NULL,       -- snapshot harga_tbs
  nilai_jual            NUMERIC(15,0) GENERATED ALWAYS AS ((berat_bruto_kg - berat_tara_kg) * harga_per_kg) STORED,
  total_luas_ha         NUMERIC(8,2) NOT NULL DEFAULT 0,  -- Σ ancak_pekerja.porsi_ha
  tarif_mandor_per_ha   NUMERIC(10,0) NOT NULL,       -- snapshot tarif_borongan
  upah_mandor           NUMERIC(12,0) GENERATED ALWAYS AS (total_luas_ha * tarif_mandor_per_ha) STORED,
  biaya_transport       NUMERIC(12,0) DEFAULT 0,
  catatan               TEXT,
  status                TEXT DEFAULT 'terkirim' CHECK (status IN ('draft', 'terkirim', 'dikonfirmasi')),
  is_locked             BOOLEAN DEFAULT FALSE,
  locked_at             TIMESTAMPTZ,
  synced                BOOLEAN DEFAULT TRUE,
  created_at            TIMESTAMPTZ DEFAULT NOW()
);

-- Porsi ancak per pekerja per sesi — dasar upah pekerja
CREATE TABLE IF NOT EXISTS ancak_pekerja (
  id                    SERIAL PRIMARY KEY,
  sesi_panen_id         INTEGER NOT NULL REFERENCES sesi_panen(id),
  pekerja_id            INTEGER NOT NULL REFERENCES pekerja(id),
  porsi_ha              NUMERIC(6,2) NOT NULL CHECK (porsi_ha > 0),
  tarif_pekerja_per_ha  NUMERIC(10,0) NOT NULL,       -- snapshot tarif_borongan
  upah_pekerja          NUMERIC(12,0) GENERATED ALWAYS AS (porsi_ha * tarif_pekerja_per_ha) STORED,
  created_at            TIMESTAMPTZ DEFAULT NOW()
);

-- ── Add-on Sertifikat Tanah (v5) — lihat migration_005_sertifikat.sql untuk changelog ──

-- Dokumen sertifikat & pendukung (file disimpan di Supabase Storage)
CREATE TABLE IF NOT EXISTS dokumen_sertifikat (
  id                SERIAL PRIMARY KEY,
  lahan_id          INTEGER NOT NULL REFERENCES lahan(id) ON DELETE CASCADE,
  jenis_dokumen     TEXT NOT NULL CHECK (jenis_dokumen IN (
                      'sertifikat_utama', 'stdb', 'sppl', 'ajb',
                      'akta_waris', 'ktp_pemilik', 'peta_lahan', 'lainnya'
                    )),
  nama_file         TEXT NOT NULL,
  storage_path      TEXT NOT NULL,          -- path di bucket Supabase Storage 'dokumen-sertifikat'
  ukuran_kb         INTEGER,
  mime_type         TEXT,                    -- image/jpeg, application/pdf
  uploaded_by       INTEGER REFERENCES users(id),
  uploaded_at       TIMESTAMPTZ DEFAULT NOW(),
  catatan           TEXT
);

CREATE INDEX IF NOT EXISTS idx_dokumen_lahan ON dokumen_sertifikat(lahan_id);

-- Riwayat kepemilikan (warisan, jual-beli, hibah)
CREATE TABLE IF NOT EXISTS riwayat_kepemilikan (
  id                    SERIAL PRIMARY KEY,
  lahan_id              INTEGER NOT NULL REFERENCES lahan(id),
  pemilik_sebelumnya    TEXT NOT NULL,
  pemilik_sekarang      TEXT NOT NULL,
  pemilik_id_baru       INTEGER REFERENCES users(id),
  jenis_pengalihan      TEXT NOT NULL CHECK (jenis_pengalihan IN (
                          'warisan', 'jual_beli', 'hibah', 'balik_nama_awal'
                        )),
  tanggal_pengalihan    DATE NOT NULL,
  nomor_akta            TEXT,
  notaris               TEXT,
  catatan               TEXT,
  divalidasi_koperasi   BOOLEAN NOT NULL DEFAULT FALSE,
  validated_by          INTEGER REFERENCES users(id),
  validated_at          TIMESTAMPTZ,
  created_at            TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_riwayat_lahan ON riwayat_kepemilikan(lahan_id);

-- Alert sertifikat otomatis (di-generate cron job harian)
CREATE TABLE IF NOT EXISTS alert_sertifikat (
  id                SERIAL PRIMARY KEY,
  lahan_id          INTEGER NOT NULL REFERENCES lahan(id),
  jenis_alert       TEXT NOT NULL CHECK (jenis_alert IN (
                      'hgu_akan_expired',
                      'sertifikat_expired',
                      'belum_ada_sertifikat',
                      'belum_ada_stdb',
                      'nama_tidak_cocok',
                      'sengketa',
                      'perlu_verifikasi_ulang'
                    )),
  tingkat_urgensi   TEXT NOT NULL CHECK (tingkat_urgensi IN ('rendah','sedang','tinggi','kritis')),
  pesan             TEXT NOT NULL,
  ditangani         BOOLEAN NOT NULL DEFAULT FALSE,
  created_at        TIMESTAMPTZ DEFAULT NOW(),
  resolved_at       TIMESTAMPTZ,
  resolved_by       INTEGER REFERENCES users(id)
);

CREATE INDEX IF NOT EXISTS idx_alert_lahan ON alert_sertifikat(lahan_id, ditangani);

-- View gabungan status sertifikat untuk dashboard admin
CREATE OR REPLACE VIEW lahan_dengan_status_sertifikat AS
SELECT
  l.id,
  l.pemilik_id,
  l.nama                      AS nama_lahan,
  l.kode,
  l.luas_ha,
  l.status_lahan,
  l.tahun_tanam,
  l.jenis_sertifikat,
  l.nomor_sertifikat,
  l.nama_pemilik_sertifikat,
  l.tanggal_terbit,
  l.masa_berlaku_sampai,
  l.status_verifikasi,
  l.verifikasi_catatan,
  l.punya_stdb,
  l.nomor_stdb,
  l.koordinat_lat,
  l.koordinat_lng,
  l.riwayat_terkunci,
  l.created_at,

  (SELECT full_name FROM users WHERE id = l.pemilik_id) AS nama_user,

  CASE
    WHEN l.nama_pemilik_sertifikat IS NULL OR TRIM(l.nama_pemilik_sertifikat) = '' THEN NULL
    WHEN LOWER(TRIM(l.nama_pemilik_sertifikat)) =
         LOWER(TRIM((SELECT full_name FROM users WHERE id = l.pemilik_id)))
    THEN TRUE
    ELSE FALSE
  END                          AS nama_cocok,

  CASE
    WHEN l.jenis_sertifikat = 'HGU' AND l.masa_berlaku_sampai < CURRENT_DATE
      THEN 'expired'
    WHEN l.jenis_sertifikat = 'HGU' AND l.masa_berlaku_sampai < CURRENT_DATE + INTERVAL '2 years'
      THEN 'akan_expired'
    WHEN l.jenis_sertifikat = 'HGU'
      THEN 'aktif'
    ELSE NULL
  END                          AS status_hgu,

  (SELECT COUNT(*) FROM alert_sertifikat
   WHERE lahan_id = l.id AND ditangani = FALSE)
                               AS jumlah_alert_aktif,

  (SELECT COUNT(*) FROM dokumen_sertifikat WHERE lahan_id = l.id)
                               AS jumlah_dokumen,

  -- Skor kelayakan 0-100, dipakai admin untuk sortir prioritas verifikasi
  (
    CASE WHEN l.status_verifikasi = 'verified' THEN 40 ELSE 0 END +
    CASE WHEN l.jenis_sertifikat IN ('SHM','HGU') THEN 30 ELSE 0 END +
    CASE WHEN l.punya_stdb = TRUE THEN 20 ELSE 0 END +
    CASE WHEN l.koordinat_lat IS NOT NULL THEN 10 ELSE 0 END
  )                            AS skor_kelayakan

FROM lahan l
WHERE l.is_active = TRUE;
