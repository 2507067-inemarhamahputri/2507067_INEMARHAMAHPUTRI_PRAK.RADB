-- =====================================================================
-- PRAKTIKUM REKAYASA & ARSITEKTUR BASIS DATA - PERTEMUAN 11
-- Nama    : Ine Marhamah Putri
-- NIM     : 2507067
-- TUGAS TERSTRUKTUR : Optimasi View pada Konteks Organisasi
--                     (Proyek: ElectroMart - toko elektronik)
-- DBMS    : PostgreSQL (DBngin) | Klien : DBeaver
--
-- View yang dievaluasi : v_rekap_pelanggan
--   Laporan "rekap belanja per pelanggan" (dipakai kasir/CS untuk melihat
--   riwayat belanja satu pelanggan). Melibatkan 3 tabel JOIN
--   (pelanggan, penjualan, detail_penjualan) + COUNT DISTINCT + SUM.
--
-- Cara pakai di DBeaver:
--   1. Nyalakan PostgreSQL di DBngin dan pakai database yang SAMA dengan
--      Tugas_Mandiri_P9.sql (tabel ElectroMart sudah terisi).
--      Jika belum ada, jalankan dulu Tugas_Mandiri_P9.sql.
--   2. Jalankan per LANGKAH (sorot blok, Alt+X). EXPLAIN dijalankan satu
--      pernyataan (Ctrl+Enter), ulangi 3 kali, catat yang ke-3.
--   3. Jalankan DARI AWAL (LANGKAH 1) sampai akhir, urut, tanpa melompat.
--      Screenshot hasil (tab "Text" / hasil EXPLAIN) untuk laporan, terutama
--      LANGKAH 3 (baseline), LANGKAH 6 (sesudah) dan LANGKAH 8 (validasi).
-- Skrip ini tidak menghapus tabel ElectroMart. Hanya membuat view,
-- indeks, dan satu tabel bantu (hasil_baseline_p11) untuk validasi.
-- ---------------------------------------------------------------------
-- LANGKAH 1 : VALIDASI DATABASE DAN STATISTIK
-- ---------------------------------------------------------------------
SELECT current_database() AS nama_database, current_user AS pengguna, version();

              -- Hasil Dari Langkah 1 (jumlah data: 2000 / 40001 / 120001) ---
SELECT (SELECT COUNT(*) FROM pelanggan)        AS total_pelanggan,
       (SELECT COUNT(*) FROM penjualan)        AS total_penjualan,
       (SELECT COUNT(*) FROM detail_penjualan) AS total_detail;

ANALYZE pelanggan;
ANALYZE penjualan;
ANALYZE detail_penjualan;

-- ---------------------------------------------------------------------
-- LANGKAH 1B : PASTIKAN KONDISI AWAL BERSIH (agar baseline = TANPA indeks uji)
-- Jika skrip ini pernah dijalankan sebelumnya, indeks uji sudah ada dan
-- baseline akan salah (sudah memakai indeks). Hapus dulu indeks uji.
-- ---------------------------------------------------------------------
DROP INDEX IF EXISTS idx_penjualan_pelanggan;
DROP INDEX IF EXISTS idx_detail_penjualan_id;
ANALYZE penjualan;
ANALYZE detail_penjualan;

              -- Hasil Dari Langkah 1B (hanya primary key yang boleh ada) ---
SELECT tablename, indexname
FROM   pg_indexes
WHERE  schemaname = 'public'
AND    tablename IN ('pelanggan', 'penjualan', 'detail_penjualan')
ORDER  BY tablename, indexname;

-- ---------------------------------------------------------------------
-- LANGKAH 2 : STANDARD VIEW YANG DIEVALUASI (skrip view awal)
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_rekap_pelanggan;
CREATE VIEW v_rekap_pelanggan AS
SELECT pl.id_pelanggan,
       pl.nama_pelanggan,
       pl.kota,
       COUNT(DISTINCT p.id_penjualan) AS jumlah_transaksi,
       SUM(d.jumlah)                  AS unit_dibeli,
       SUM(d.subtotal)                AS total_belanja
FROM   pelanggan pl
JOIN   penjualan p        ON p.id_pelanggan = pl.id_pelanggan
JOIN   detail_penjualan d ON d.id_penjualan = p.id_penjualan
GROUP  BY pl.id_pelanggan, pl.nama_pelanggan, pl.kota;

              -- Hasil Dari Langkah 2 (hasil view untuk pelanggan uji PLG00123) ---
SELECT * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123';

-- ---------------------------------------------------------------------
-- LANGKAH 3 : BASELINE (parameter uji: id_pelanggan = 'PLG00123')
-- CATAT : Planning Time, Execution Time, Total Cost, estimated vs actual
--         rows, loops, Buffers (shared hit/read), Rows Removed by Filter
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 3 (BASELINE: SEBELUM optimasi) ---
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123';

-- Simpan hasil baseline untuk validasi kesetaraan di LANGKAH 8
DROP TABLE IF EXISTS hasil_baseline_p11;
CREATE TABLE hasil_baseline_p11 AS
SELECT * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123';

-- ---------------------------------------------------------------------
-- LANGKAH 4 : TEMUAN DARI EXECUTION PLAN (minimal 2) + BUKTI
--   T1. Seq Scan pada detail_penjualan membaca SELURUH 120.001 baris,
--       padahal hanya 60 baris milik pelanggan PLG00123 yang dibutuhkan.
--   T2. Seq Scan pada penjualan membaca 40.001 baris, lalu membuang
--       sisanya (Rows Removed by Filter) sehingga hanya 20 baris lolos.
-- Bukti pendukung:
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 4a (berapa baris yang benar-benar dibutuhkan) ---
SELECT (SELECT COUNT(*) FROM penjualan)                               AS penjualan_total,
       (SELECT COUNT(*) FROM penjualan WHERE id_pelanggan = 'PLG00123') AS penjualan_pelanggan,
       (SELECT COUNT(*) FROM detail_penjualan)                        AS detail_total,
       (SELECT COUNT(*) FROM detail_penjualan d JOIN penjualan p ON p.id_penjualan = d.id_penjualan
         WHERE p.id_pelanggan = 'PLG00123')                           AS detail_pelanggan;

              -- Hasil Dari Langkah 4b (apakah statistik akurat? bandingkan rows= dan actual rows=) ---
EXPLAIN ANALYZE
SELECT * FROM penjualan WHERE id_pelanggan = 'PLG00123';

              -- Hasil Dari Langkah 4c (indeks yang sudah ada) ---
SELECT tablename, indexname, indexdef
FROM   pg_indexes
WHERE  schemaname = 'public'
AND    tablename IN ('pelanggan', 'penjualan', 'detail_penjualan')
ORDER  BY tablename, indexname;

-- ---------------------------------------------------------------------
-- LANGKAH 5 : HIPOTESIS ROOT CAUSE DAN INTERVENSI YANG DIPILIH
--   H1. Kolom penjualan.id_pelanggan (foreign key) belum punya indeks,
--       sehingga mencari 20 transaksi satu pelanggan harus membaca 40.001
--       baris. Bukti: Seq Scan penjualan + Rows Removed by Filter (T2).
--   H2. Kolom detail_penjualan.id_penjualan (foreign key) belum punya
--       indeks, sehingga join ke detail membaca seluruh 120.001 baris
--       lalu di-hash. Bukti: Seq Scan detail_penjualan (T1).
--   Statistik planner TIDAK bermasalah (estimasi mendekati aktual,
--   LANGKAH 4b), jadi ANALYZE saja tidak cukup.
--
--   INTERVENSI : dua indeks pada kolom foreign key di atas.
--   ALASAN     : filter pada id_pelanggan sangat selektif (20 dari 40.001
--                transaksi = 0,05%), pola akses berupa pencarian per
--                pelanggan. Materialized View tidak dipilih karena
--                laporan ini dilihat per pelanggan dan harus selalu
--                terbaru (data transaksi terus bertambah).
--   TRADE-OFF  : indeks memakai ruang dan memperlambat INSERT/UPDATE/DELETE
--                (lihat LANGKAH 9).
-- ---------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_penjualan_pelanggan ON penjualan (id_pelanggan);
CREATE INDEX IF NOT EXISTS idx_detail_penjualan_id ON detail_penjualan (id_penjualan);
ANALYZE penjualan;
ANALYZE detail_penjualan;

-- ---------------------------------------------------------------------
-- LANGKAH 6 : UJI ULANG (PARAMETER DAN DATASET SAMA)
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 6 (SESUDAH optimasi) ---
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123';

-- ---------------------------------------------------------------------
-- LANGKAH 7 : UJI PEMBANDING - FILTER KURANG SELEKTIF (kota = 'Garut')
-- Kota Garut mencakup 400 pelanggan (20% data). Indeks tidak lagi
-- banyak membantu: ini menunjukkan indeks hanya efektif jika filter
-- selektif, dan planner tidak dipaksa memakainya.
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 7 (filter tidak selektif, plan tetap Seq Scan/Hash Join) ---
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_rekap_pelanggan WHERE kota = 'Garut';

-- ---------------------------------------------------------------------
-- LANGKAH 8 : VALIDASI HASIL (harus 0 baris = hasil setara)
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 8a (selisih dua arah, harus kosong) ---
(
SELECT * FROM hasil_baseline_p11
EXCEPT ALL
SELECT * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123'
)
UNION ALL
(
SELECT * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123'
EXCEPT ALL
SELECT * FROM hasil_baseline_p11
);

              -- Hasil Dari Langkah 8b (nilai sebelum dan sesudah berdampingan) ---
SELECT 'sebelum' AS kondisi, * FROM hasil_baseline_p11
UNION ALL
SELECT 'sesudah', * FROM v_rekap_pelanggan WHERE id_pelanggan = 'PLG00123';

-- ---------------------------------------------------------------------
-- LANGKAH 9 : TRADE-OFF INDEKS (ruang penyimpanan)
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 9 (ukuran indeks dibanding tabel) ---
SELECT 'idx_penjualan_pelanggan' AS objek, pg_size_pretty(pg_relation_size('idx_penjualan_pelanggan')) AS ukuran
UNION ALL SELECT 'idx_detail_penjualan_id', pg_size_pretty(pg_relation_size('idx_detail_penjualan_id'))
UNION ALL SELECT 'tabel penjualan',         pg_size_pretty(pg_relation_size('penjualan'))
UNION ALL SELECT 'tabel detail_penjualan',  pg_size_pretty(pg_relation_size('detail_penjualan'));

-- Bersihkan tabel bantu validasi (indeks dan view tetap dipertahankan)
DROP TABLE IF EXISTS hasil_baseline_p11;

-- ---------------------------------------------------------------------
-- LANGKAH 10 : TABEL PERBANDINGAN DAN KESIMPULAN (isi dari hasilmu)
--
--   Parameter          | Sebelum        | Sesudah          | Interpretasi
--   -------------------+----------------+------------------+-------------
--   Planning Time (ms) | ......         | ......           | ......
--   Execution Time(ms) | ......         | ......           | ...... %
--   Total Cost         | ......         | ......           | ...... %
--   Actual Rows/Loops  | ......         | ......           | ......
--   Shared Hit/Read    | ......         | ......           | ......
--   Hasil validasi     | -              | 0 baris selisih  | setara
--   Rumus : (sebelum - sesudah) / sebelum x 100 %
--
--   Node yang berubah : Seq Scan detail_penjualan + Hash Join
--                       -> Index Scan idx_detail_penjualan_id (loops=20)
--                       Seq Scan penjualan -> Bitmap Index Scan idx_penjualan_pelanggan
--
-- Kesimpulan : ......
-- Rekomendasi: indeks pada kolom foreign key yang sering dipakai filter/join;
--              pantau biaya penulisan data; gunakan Materialized View
--              untuk laporan agregat besar (lihat Pertemuan 9 dan 10).
-- Unggah laporan, skrip SQL ini, dan screenshot plan ke GitHub.
-- =====================================================================
