-- Migration 005: Add-on Sertifikat Tanah + status lahan kosong/ditanam — 11 Jul 2026
-- Jalankan di Supabase SQL Editor setelah migration_003_agronomi.sql.
-- Idempoten (aman dijalankan ulang). Tabel ini juga sudah digabung ke schema.sql.

-- ── Kolom baru & relaksasi NOT NULL di tabel lahan ──────────────────────────
-- tahun_tanam & nomor_sertifikat dulu wajib diisi saat daftar lahan — ini salah
-- untuk lahan yang belum ditanam (baru dibuka) atau yang belum punya sertifikat
-- resmi (masih SKT/Girik/belum ada). Sekarang keduanya boleh NULL, tapi tetap
-- wajib kalau status_lahan = 'ditanam' (lihat CHECK constraint di bawah).
ALTER TABLE lahan ALTER COLUMN tahun_tanam DROP NOT NULL;
ALTER TABLE lahan ALTER COLUMN nomor_sertifikat DROP NOT NULL;

ALTER TABLE lahan
  ADD COLUMN IF NOT EXISTS status_lahan            TEXT NOT NULL DEFAULT 'ditanam'
                            CHECK (status_lahan IN ('kosong', 'ditanam')),
  ADD COLUMN IF NOT EXISTS jenis_sertifikat        TEXT CHECK (jenis_sertifikat IN (
                              'SHM', 'HGU', 'HGB', 'SKT', 'Girik', 'AJB', 'Belum ada'
                            )) DEFAULT 'Belum ada',
  ADD COLUMN IF NOT EXISTS nama_pemilik_sertifikat TEXT,   -- bisa beda dengan user (warisan blm balik nama)
  ADD COLUMN IF NOT EXISTS tanggal_terbit          DATE,
  ADD COLUMN IF NOT EXISTS masa_berlaku_sampai     DATE,   -- untuk HGU (35 tahun)
  ADD COLUMN IF NOT EXISTS punya_stdb              BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS nomor_stdb              TEXT,
  ADD COLUMN IF NOT EXISTS koordinat_lat           NUMERIC(10,7),
  ADD COLUMN IF NOT EXISTS koordinat_lng           NUMERIC(10,7),
  ADD COLUMN IF NOT EXISTS status_verifikasi       TEXT NOT NULL DEFAULT 'pending' CHECK (status_verifikasi IN (
                              'pending', 'verified', 'ditolak', 'perlu_perbaikan'
                            )),
  ADD COLUMN IF NOT EXISTS verifikasi_catatan      TEXT,
  ADD COLUMN IF NOT EXISTS verified_by             INTEGER REFERENCES users(id),
  ADD COLUMN IF NOT EXISTS verified_at             TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS riwayat_terkunci        BOOLEAN NOT NULL DEFAULT FALSE; -- FR-S33: terkunci sampai riwayat kepemilikan divalidasi

-- Lahan kosong (belum ditanam) tidak mungkin punya umur pohon.
-- Lahan yang sudah ditanam wajib punya tahun_tanam.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'lahan_status_tahun_tanam_check'
  ) THEN
    ALTER TABLE lahan ADD CONSTRAINT lahan_status_tahun_tanam_check
      CHECK (
        (status_lahan = 'kosong' AND tahun_tanam IS NULL)
        OR (status_lahan = 'ditanam' AND tahun_tanam IS NOT NULL)
      );
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_lahan_status_verifikasi ON lahan(status_verifikasi);

-- ── Dokumen sertifikat & pendukung (file disimpan di Supabase Storage) ──────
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

-- ── Riwayat kepemilikan (warisan, jual-beli, hibah) ─────────────────────────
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

-- ── Alert sertifikat otomatis (di-generate cron job harian) ─────────────────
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

-- ── View gabungan untuk dashboard admin ─────────────────────────────────────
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
