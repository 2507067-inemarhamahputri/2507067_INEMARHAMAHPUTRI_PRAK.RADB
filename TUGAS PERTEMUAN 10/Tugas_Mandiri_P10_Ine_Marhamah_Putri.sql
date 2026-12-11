-- =====================================================================
-- PRAKTIKUM REKAYASA & ARSITEKTUR BASIS DATA - PERTEMUAN 10
-- Nama    : Ine Marhamah Putri
-- NIM     : 2507067
-- TUGAS MANDIRI : Analisis Root Cause pada View Proyek Basis Data
--                 (Proyek: ElectroMart - toko elektronik)
-- ---------------------------------------------------------------------
-- LANGKAH 1 : VALIDASI DATABASE DAN STATISTIK
-- ---------------------------------------------------------------------
SELECT current_database() AS nama_database, version();

              -- Hasil Dari Langkah 1 (jumlah data harus 2000 / 200 / 40000 / 120000) ---
SELECT (SELECT COUNT(*) FROM pelanggan)        AS total_pelanggan,
       (SELECT COUNT(*) FROM produk)           AS total_produk,
       (SELECT COUNT(*) FROM penjualan)        AS total_penjualan,
       (SELECT COUNT(*) FROM detail_penjualan) AS total_detail;

ANALYZE pelanggan;
ANALYZE produk;
ANALYZE penjualan;
ANALYZE detail_penjualan;

-- ---------------------------------------------------------------------
-- LANGKAH 2 : BASELINE (STANDARD VIEW, FILTER kategori = 'Laptop')
-- CATAT : Planning Time, Execution Time, Total Cost, estimated rows vs
--         actual rows, loops, Buffers (shared hit/read), Rows Removed by Filter
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 2 (BASELINE: SEBELUM optimasi) ---
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT * FROM v_laporan_penjualan_kategori WHERE kategori = 'Laptop';

-- ---------------------------------------------------------------------
-- LANGKAH 3 : DIAGNOSIS ROOT CAUSE
-- Kandidat bottleneck yang dibuktikan dari plan LANGKAH 2:
--   K1. Seq Scan pada detail_penjualan membaca SELURUH 120.000 baris,
--       padahal hanya baris milik produk kategori Laptop yang dipakai.
--   K2. Node Sort + GroupAggregate harus mengurutkan ~19.800 baris hasil
--       join setiap kali view dipanggil (akibat COUNT(DISTINCT ...)).
--   K3. Hash Join berlapis: penjualan (40.000 baris) dan pelanggan
--       di-hash ulang pada setiap pemanggilan.
-- Bukti pendukung (jalankan, lalu screenshot):
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 3a (berapa baris detail yang benar-benar dipakai) ---
SELECT COUNT(*) AS baris_detail_total,
       COUNT(*) FILTER (WHERE pr.kategori = 'Laptop') AS baris_detail_laptop,
       ROUND(100.0 * COUNT(*) FILTER (WHERE pr.kategori = 'Laptop') / COUNT(*), 1) AS persen_dipakai
FROM   detail_penjualan d
JOIN   produk pr ON pr.id_produk = d.id_produk;

              -- Hasil Dari Langkah 3b (jumlah baris sebelum dan sesudah agregasi) ---
SELECT (SELECT COUNT(*) FROM v_laporan_penjualan_kategori WHERE kategori = 'Laptop') AS baris_hasil_view,
       (SELECT COUNT(*) FROM detail_penjualan d JOIN produk pr ON pr.id_produk = d.id_produk
         WHERE pr.kategori = 'Laptop') AS baris_diproses_per_panggilan;

              -- Hasil Dari Langkah 3c (apakah statistik planner akurat? bandingkan rows= dan actual rows=) ---
EXPLAIN ANALYZE
SELECT * FROM detail_penjualan d JOIN produk pr ON pr.id_produk = d.id_produk
WHERE pr.kategori = 'Laptop';

              -- Hasil Dari Langkah 3d (indeks apa saja yang sudah ada) ---
SELECT tablename, indexname, indexdef
FROM   pg_indexes
WHERE  schemaname = 'public'
AND    tablename IN ('produk', 'penjualan', 'detail_penjualan', 'pelanggan')
ORDER  BY tablename, indexname;

-- ---------------------------------------------------------------------
-- LANGKAH 4 : UJI KANDIDAT 1 - INDEKS PADA KOLOM JOIN/FILTER
-- Pola akses yang ditargetkan: detail_penjualan dicari lewat id_produk
-- (hasil filter kategori) dan id_penjualan (kolom join ke penjualan).
-- PostgreSQL tidak membuat indeks otomatis pada kolom foreign key.
-- ---------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_detail_produk    ON detail_penjualan (id_produk);
CREATE INDEX IF NOT EXISTS idx_detail_penjualan ON detail_penjualan (id_penjualan);
ANALYZE detail_penjualan;

              -- Hasil Dari Langkah 4 (apakah planner memakai indeks? lihat jenis scan) ---
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT * FROM v_laporan_penjualan_kategori WHERE kategori = 'Laptop';

-- Catatan: Laptop mencakup sekitar 1/6 baris detail (lihat LANGKAH 3a),
-- filter kurang selektif sehingga Seq Scan tetap lebih murah bagi planner.
-- Indeks tidak dipaksa. Hapus indeks uji agar tidak menambah biaya
-- INSERT/UPDATE/DELETE tanpa manfaat:
DROP INDEX IF EXISTS idx_detail_produk;
DROP INDEX IF EXISTS idx_detail_penjualan;
ANALYZE detail_penjualan;

-- ---------------------------------------------------------------------
-- LANGKAH 5 : INTERVENSI OPTIMASI - MATERIALIZED VIEW + INDEKS
-- Alasan: root cause (K1-K3) adalah pekerjaan join + agregasi yang
-- DIULANG pada setiap pemanggilan view. Indeks tidak mengubahnya.
-- Materialized View menyimpan hasil agregasi (jumlah baris kecil),
-- sehingga pembacaan tidak lagi menyentuh 4 tabel sumber.
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW IF NOT EXISTS mv_laporan_penjualan_kategori AS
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

CREATE INDEX IF NOT EXISTS idx_mv_lap_kategori ON mv_laporan_penjualan_kategori (kategori);
REFRESH MATERIALIZED VIEW mv_laporan_penjualan_kategori;
ANALYZE mv_laporan_penjualan_kategori;

-- ---------------------------------------------------------------------
-- LANGKAH 6 : UJI ULANG (PARAMETER SAMA: kategori = 'Laptop')
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 6 (SESUDAH optimasi) ---
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT * FROM mv_laporan_penjualan_kategori WHERE kategori = 'Laptop';

-- ---------------------------------------------------------------------
-- LANGKAH 7 : VALIDASI HASIL (harus setara secara logis)
-- Kedua kueri di bawah harus menghasilkan 0 baris (tidak ada selisih).
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 7a (ada di view tetapi tidak di MV) ---
SELECT * FROM v_laporan_penjualan_kategori  WHERE kategori = 'Laptop'
EXCEPT
SELECT * FROM mv_laporan_penjualan_kategori WHERE kategori = 'Laptop';

              -- Hasil Dari Langkah 7b (ada di MV tetapi tidak di view) ---
SELECT * FROM mv_laporan_penjualan_kategori WHERE kategori = 'Laptop'
EXCEPT
SELECT * FROM v_laporan_penjualan_kategori  WHERE kategori = 'Laptop';

              -- Hasil Dari Langkah 7c (jumlah baris dan total harus sama) ---
SELECT (SELECT COUNT(*) FROM v_laporan_penjualan_kategori  WHERE kategori = 'Laptop') AS baris_view,
       (SELECT COUNT(*) FROM mv_laporan_penjualan_kategori WHERE kategori = 'Laptop') AS baris_mv,
       (SELECT SUM(total_penjualan) FROM v_laporan_penjualan_kategori  WHERE kategori = 'Laptop') AS total_view,
       (SELECT SUM(total_penjualan) FROM mv_laporan_penjualan_kategori WHERE kategori = 'Laptop') AS total_mv;

-- ---------------------------------------------------------------------
-- LANGKAH 8 : TRADE-OFF - FRESHNESS, BIAYA REFRESH, RUANG PENYIMPANAN
-- ---------------------------------------------------------------------
-- Data uji (akan dihapus lagi di akhir langkah ini)
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, total_harga)
VALUES ('TRX9999998', CURRENT_DATE, 'PLG00001', 2000000);
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX9999998', 'PRD0006', 2, 1000000, 2000000);   -- PRD0006 berkategori Laptop

              -- Hasil Dari Langkah 8a (view langsung ikut berubah) ---
SELECT SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   v_laporan_penjualan_kategori  WHERE kategori = 'Laptop';
              -- Hasil Dari Langkah 8b (MV belum berubah = data basi / stale) ---
SELECT SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   mv_laporan_penjualan_kategori WHERE kategori = 'Laptop';

REFRESH MATERIALIZED VIEW mv_laporan_penjualan_kategori;

              -- Hasil Dari Langkah 8c (setelah REFRESH, angka kembali sama) ---
SELECT SUM(jumlah_transaksi) AS jml_transaksi, SUM(total_penjualan) AS total
FROM   mv_laporan_penjualan_kategori WHERE kategori = 'Laptop';

-- Hapus data uji, lalu refresh lagi agar MV kembali sesuai tabel sumber
DELETE FROM detail_penjualan WHERE id_penjualan = 'TRX9999998';
DELETE FROM penjualan        WHERE id_penjualan = 'TRX9999998';
REFRESH MATERIALIZED VIEW mv_laporan_penjualan_kategori;

              -- Hasil Dari Langkah 8d (biaya refresh = biaya kueri agregasi penuh tanpa filter) ---
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_laporan_penjualan_kategori;

              -- Hasil Dari Langkah 8e (ruang penyimpanan MV dibanding tabel sumber) ---
SELECT 'mv_laporan_penjualan_kategori' AS objek,
       pg_size_pretty(pg_total_relation_size('mv_laporan_penjualan_kategori')) AS ukuran
UNION ALL
SELECT 'detail_penjualan', pg_size_pretty(pg_total_relation_size('detail_penjualan'))
UNION ALL
SELECT 'penjualan',        pg_size_pretty(pg_total_relation_size('penjualan'));

-- ---------------------------------------------------------------------
-- LANGKAH 9 : LAPORAN SINGKAT (isi dari hasil EXPLAIN-mu, 2-4 halaman)
--
-- Tabel perbandingan (isi dari LANGKAH 2 dan LANGKAH 6):
--   Parameter          | Sebelum (Std View) | Sesudah (Mat. View) | Perubahan
--   -------------------+--------------------+---------------------+----------
--   Planning Time (ms) | ......             | ......              | ...... %
--   Execution Time(ms) | ......             | ......              | ...... %
--   Total Cost         | ......             | ......              | ...... %
--   Node utama         | Seq Scan + Hash Join + Sort + GroupAggregate | Index Scan pada MV
--   Rows hasil         | ......             | ......              |
--   Buffers shared hit | ......             | ......              |
--   Rumus : (sebelum - sesudah) / sebelum x 100 %  (cost dihitung terpisah)
--
-- Diagnosis root cause (bukti dari plan LANGKAH 2 dan LANGKAH 3):
--   1. Seq Scan detail_penjualan: rows=120001, hanya ~19.800 baris dipakai.
--   2. Sort + GroupAggregate memproses ~19.800 baris setiap panggilan.
--   3. Estimasi planner akurat (rows= mendekati actual rows) -> bukan
--      masalah statistik; penyebabnya adalah volume kerja join + agregasi.
--   4. Indeks (LANGKAH 4) tidak dipakai planner karena filter kurang selektif.
--
--   5. Tanpa filter (LANGKAH 8d) Sort memakai external merge ke disk
--      (Sort Method: external merge) -> inilah mahalnya REFRESH.
--
-- Trade-off MV: data bisa basi (butuh REFRESH), butuh ruang penyimpanan,
--   dan REFRESH menjalankan ulang kueri agregasi penuh (LANGKAH 8d).
-- =====================================================================
