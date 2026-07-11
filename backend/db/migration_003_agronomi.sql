-- Migration 003: Modul Agronomi (Pupuk, Pohon, Hama, Cuaca) — 11 Jul 2026
-- Jalankan di Supabase SQL Editor. Idempoten (aman dijalankan ulang).
-- Tabel ini juga sudah digabung ke schema.sql sebagai source-of-truth tunggal.

-- Jadwal rutin pemupukan per lahan
CREATE TABLE IF NOT EXISTS jadwal_pemupukan (
  id               SERIAL PRIMARY KEY,
  lahan_id         INTEGER NOT NULL REFERENCES lahan(id),
  nama_pupuk       TEXT NOT NULL,
  dosis_kg_per_ha  NUMERIC(8,2) NOT NULL,
  interval_minggu  INTEGER NOT NULL CHECK (interval_minggu > 0),
  mulai_dari       DATE NOT NULL,
  catatan          TEXT,
  is_active        BOOLEAN DEFAULT TRUE,
  created_at       TIMESTAMPTZ DEFAULT NOW()
);

-- Realisasi aktual kapan pupuk benar-benar diberikan (boleh di luar jadwal, jadwal_id NULL)
CREATE TABLE IF NOT EXISTS realisasi_pemupukan (
  id               SERIAL PRIMARY KEY,
  lahan_id         INTEGER NOT NULL REFERENCES lahan(id),
  jadwal_id        INTEGER REFERENCES jadwal_pemupukan(id),
  tanggal          DATE NOT NULL,
  nama_pupuk       TEXT NOT NULL,
  dosis_kg_per_ha  NUMERIC(8,2),
  total_kg         NUMERIC(10,2),
  biaya            NUMERIC(12,0),
  catatan          TEXT,
  created_by       INTEGER REFERENCES users(id),
  created_at       TIMESTAMPTZ DEFAULT NOW()
);

-- Observasi kondisi pohon periodik
CREATE TABLE IF NOT EXISTS kondisi_pohon (
  id                    SERIAL PRIMARY KEY,
  lahan_id              INTEGER NOT NULL REFERENCES lahan(id),
  tanggal_observasi     DATE NOT NULL,
  rata_rata_tinggi_cm   INTEGER,
  jumlah_pohon_aktif    INTEGER NOT NULL,
  jumlah_pohon_mati     INTEGER NOT NULL DEFAULT 0,
  kondisi_umum          TEXT NOT NULL CHECK (kondisi_umum IN ('sangat_baik','baik','cukup','buruk')),
  catatan_visual        TEXT,
  created_by            INTEGER REFERENCES users(id),
  created_at            TIMESTAMPTZ DEFAULT NOW()
);

-- Laporan hama & penyakit
CREATE TABLE IF NOT EXISTS laporan_hama (
  id                  SERIAL PRIMARY KEY,
  lahan_id            INTEGER NOT NULL REFERENCES lahan(id),
  tanggal             DATE NOT NULL,
  jenis_hama          TEXT NOT NULL,
  tingkat_serangan    TEXT NOT NULL CHECK (tingkat_serangan IN ('ringan','sedang','berat')),
  luas_terdampak_ha   NUMERIC(6,2),
  tindakan            TEXT,
  biaya_penanganan    NUMERIC(12,0),
  sudah_ditangani     BOOLEAN DEFAULT FALSE,
  created_by          INTEGER REFERENCES users(id),
  created_at          TIMESTAMPTZ DEFAULT NOW()
);

-- Kondisi cuaca mingguan (minggu_ke = tanggal Senin minggu tsb)
CREATE TABLE IF NOT EXISTS catatan_cuaca (
  id               SERIAL PRIMARY KEY,
  lahan_id         INTEGER NOT NULL REFERENCES lahan(id),
  minggu_ke        DATE NOT NULL,
  curah_hujan_mm   NUMERIC(8,2),
  kondisi_dominan  TEXT NOT NULL CHECK (kondisi_dominan IN ('sangat_kering','kering','normal','basah','sangat_basah')),
  catatan          TEXT,
  created_by       INTEGER REFERENCES users(id),
  created_at       TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE (lahan_id, minggu_ke)
);
