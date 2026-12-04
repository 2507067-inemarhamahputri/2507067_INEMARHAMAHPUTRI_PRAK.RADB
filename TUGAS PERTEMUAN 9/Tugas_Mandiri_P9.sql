-- =====================================================================
-- PRAKTIKUM REKAYASA & ARSITEKTUR BASIS DATA - PERTEMUAN 9
-- Nama    : Ine Marhamah Putri
-- NIM     : 2507067
-- TUGAS MANDIRI : Optimasi View Pertama pada Proyek Basis Data
--                 (Proyek: ElectroMart - toko elektronik)
-- ---------------------------------------------------------------------
-- LANGKAH 1 : BERSIHKAN OBJEK LAMA DAN BUAT TABEL
-- ---------------------------------------------------------------------
DROP MATERIALIZED VIEW IF EXISTS mv_laporan_penjualan_kategori;
DROP VIEW IF EXISTS v_laporan_penjualan_kategori;
DROP TABLE IF EXISTS detail_penjualan, penjualan, produk, pelanggan CASCADE;

CREATE TABLE pelanggan (
    id_pelanggan   VARCHAR(10) PRIMARY KEY,
    nama_pelanggan VARCHAR(60) NOT NULL,
    kota           VARCHAR(40)
);

CREATE TABLE produk (
    id_produk   VARCHAR(10) PRIMARY KEY,
    nama_produk VARCHAR(80) NOT NULL,
    kategori    VARCHAR(30) NOT NULL,
    harga       NUMERIC(12,2) NOT NULL,
    stok        INT NOT NULL
);

CREATE TABLE penjualan (
    id_penjualan VARCHAR(12) PRIMARY KEY,
    tanggal      DATE NOT NULL,
    id_pelanggan VARCHAR(10) REFERENCES pelanggan(id_pelanggan),
    total_harga  NUMERIC(14,2) NOT NULL DEFAULT 0
);

CREATE TABLE detail_penjualan (
    id_detail    SERIAL PRIMARY KEY,
    id_penjualan VARCHAR(12) REFERENCES penjualan(id_penjualan),
    id_produk    VARCHAR(10) REFERENCES produk(id_produk),
    jumlah       INT NOT NULL,
    harga_satuan NUMERIC(12,2) NOT NULL,
    subtotal     NUMERIC(14,2) NOT NULL
);

-- ---------------------------------------------------------------------
-- LANGKAH 2 : ISI DATA
--   pelanggan 2.000 | produk 200 | penjualan 40.000 | detail 120.000
-- ---------------------------------------------------------------------
INSERT INTO pelanggan (id_pelanggan, nama_pelanggan, kota)
SELECT 'PLG' || LPAD(i::text, 5, '0'),
       'Pelanggan ' || i,
       (ARRAY['Garut','Bandung','Jakarta','Tasikmalaya','Cirebon'])[(i % 5) + 1]
FROM generate_series(1, 2000) AS i;

INSERT INTO produk (id_produk, nama_produk, kategori, harga, stok)
SELECT 'PRD' || LPAD(i::text, 4, '0'),
       'Produk Elektronik ' || i,
       (ARRAY['Laptop','Smartphone','Aksesoris','Audio','Monitor','Printer'])[(i % 6) + 1],
       50000 + ((i * 37) % 300) * 50000,
       10 + (i % 90)
FROM generate_series(1, 200) AS i;

INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan)
SELECT 'TRX' || LPAD(i::text, 7, '0'),
       CURRENT_DATE - (i % 540),
       'PLG' || LPAD((((i * 11) % 2000) + 1)::text, 5, '0')
FROM generate_series(1, 40000) AS i;

-- 3 baris detail untuk setiap penjualan
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
SELECT 'TRX' || LPAD(((i - 1) / 3 + 1)::text, 7, '0'),
       p.id_produk,
       1 + (i % 4),
       p.harga,
       (1 + (i % 4)) * p.harga
FROM generate_series(1, 120000) AS i
JOIN produk p ON p.id_produk = 'PRD' || LPAD((((i * 17) % 200) + 1)::text, 4, '0');

UPDATE penjualan p
SET    total_harga = x.total
FROM  (SELECT id_penjualan, SUM(subtotal) AS total
       FROM detail_penjualan GROUP BY id_penjualan) x
WHERE  x.id_penjualan = p.id_penjualan;

ANALYZE pelanggan;
ANALYZE produk;
ANALYZE penjualan;
ANALYZE detail_penjualan;

              -- Hasil Dari Langkah 2 (verifikasi jumlah baris) ---
SELECT (SELECT COUNT(*) FROM pelanggan)        AS total_pelanggan,
       (SELECT COUNT(*) FROM produk)           AS total_produk,
       (SELECT COUNT(*) FROM penjualan)        AS total_penjualan,
       (SELECT COUNT(*) FROM detail_penjualan) AS total_detail;

-- ---------------------------------------------------------------------
-- LANGKAH 3 : STANDARD VIEW (kueri laporan utama)
-- ---------------------------------------------------------------------
CREATE VIEW v_laporan_penjualan_kategori AS
SELECT pr.kategori,
       DATE_TRUNC('month', p.tanggal)::date AS bulan,
       pl.kota,
       COUNT(DISTINCT p.id_penjualan)       AS jumlah_transaksi,
       SUM(d.jumlah)                        AS unit_terjual,
       SUM(d.subtotal)                      AS total_penjualan
FROM   penjualan p
JOIN   detail_penjualan d ON d.id_penjualan = p.id_penjualan
JOIN   produk pr          ON pr.id_produk   = d.id_produk
JOIN   pelanggan pl       ON pl.id_pelanggan = p.id_pelanggan
GROUP  BY pr.kategori, DATE_TRUNC('month', p.tanggal)::date, pl.kota;

              -- Hasil Dari Langkah 3 (cuplikan isi view) ---
SELECT * FROM v_laporan_penjualan_kategori
ORDER  BY bulan DESC, kategori LIMIT 20;

-- ---------------------------------------------------------------------
-- LANGKAH 4 : BASELINE KINERJA PROYEK (STANDARD VIEW)
-- CATAT : Execution Time (ms) dan Total Cost (angka kedua "cost=a..b")
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 4 (BASELINE: SEBELUM optimasi) ---
EXPLAIN ANALYZE
SELECT * FROM v_laporan_penjualan_kategori WHERE kategori = 'Laptop';

-- ---------------------------------------------------------------------
-- LANGKAH 5 : OPTIMASI - MATERIALIZED VIEW + INDEKS
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_laporan_penjualan_kategori AS
SELECT pr.kategori,
       DATE_TRUNC('month', p.tanggal)::date AS bulan,
       pl.kota,
       COUNT(DISTINCT p.id_penjualan)       AS jumlah_transaksi,
       SUM(d.jumlah)                        AS unit_terjual,
       SUM(d.subtotal)                      AS total_penjualan
FROM   penjualan p
JOIN   detail_penjualan d ON d.id_penjualan = p.id_penjualan
JOIN   produk pr          ON pr.id_produk   = d.id_produk
JOIN   pelanggan pl       ON pl.id_pelanggan = p.id_pelanggan
GROUP  BY pr.kategori, DATE_TRUNC('month', p.tanggal)::date, pl.kota;

CREATE INDEX idx_mv_lap_kategori ON mv_laporan_penjualan_kategori (kategori);
ANALYZE mv_laporan_penjualan_kategori;

              -- Hasil Dari Langkah 5 (jumlah baris MV = jumlah baris view) ---
SELECT (SELECT COUNT(*) FROM v_laporan_penjualan_kategori)  AS baris_view,
       (SELECT COUNT(*) FROM mv_laporan_penjualan_kategori) AS baris_mv;

-- ---------------------------------------------------------------------
-- LANGKAH 6 : EXPLAIN ANALYZE SETELAH OPTIMASI
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 6 (SESUDAH optimasi) ---
EXPLAIN ANALYZE
SELECT * FROM mv_laporan_penjualan_kategori WHERE kategori = 'Laptop';

-- ---------------------------------------------------------------------
-- LANGKAH 7 : UJI SINKRONISASI (REFRESH)
-- ---------------------------------------------------------------------
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, total_harga)
VALUES ('TRX9999999', CURRENT_DATE, 'PLG00001', 1000000);
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX9999999', 'PRD0006', 1, 1000000, 1000000);   -- PRD0006 berkategori Laptop

              -- Hasil Dari Langkah 7a (view standar langsung ikut berubah) ---
SELECT kategori, SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   v_laporan_penjualan_kategori  WHERE kategori = 'Laptop' GROUP BY kategori;
              -- Hasil Dari Langkah 7b (MV belum berubah) ---
SELECT kategori, SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   mv_laporan_penjualan_kategori WHERE kategori = 'Laptop' GROUP BY kategori;

REFRESH MATERIALIZED VIEW mv_laporan_penjualan_kategori;

              -- Hasil Dari Langkah 7c (setelah REFRESH, angka kembali sama) ---
SELECT kategori, SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   v_laporan_penjualan_kategori  WHERE kategori = 'Laptop' GROUP BY kategori;
SELECT kategori, SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   mv_laporan_penjualan_kategori WHERE kategori = 'Laptop' GROUP BY kategori;

