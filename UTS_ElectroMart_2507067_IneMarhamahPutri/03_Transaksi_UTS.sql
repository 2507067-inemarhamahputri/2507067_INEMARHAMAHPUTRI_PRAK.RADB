-- =====================================================================
-- UTS PRAKTIKUM - ElectroMart
-- Nama	   : Ine Marhamah Putri
-- TUGAS 3 : PENGELOLAAN TRANSAKSI
-- Jalankan sebagai root, SATU KALI, dalam SATU koneksi (Alt+X)
-- Prasyarat : 01_Indexing_UTS.sql sudah dijalankan
--
-- PENTING : jalankan file ini SEBELUM 05_Function_Trigger_UTS.sql.
--   Di sini stok dan log_stok diperbarui MANUAL di dalam transaksi.
--   Setelah trigger Tugas 5 ada, stok dikurangi otomatis oleh trigger
--   (kalau tidak berurutan, stok terpotong dua kali).
-- Mengulang file ini: jalankan ulang 01_Indexing_UTS.sql terlebih dahulu.
-- --------------------------------------------------------------------
-- LANGKAH 1 : KEADAAN AWAL
-- ---------------------------------------------------------------------
USE electromart;

              -- Hasil Dari Langkah 1 ---
SELECT id_produk, nama_produk, stok
FROM   produk
WHERE  id_produk IN ('PRD001','PRD002','PRD006','PRD008','PRD010')
ORDER  BY id_produk;

-- ---------------------------------------------------------------------
-- LANGKAH 2 : SKENARIO A - TRANSAKSI PENJUALAN BERHASIL
-- (START TRANSACTION + COMMIT)
-- Pelanggan PLG005 membeli 1 Laptop (PRD001) dan 2 Mouse (PRD002).
-- Total = 14.500.000 + 500.000 = 15.000.000 -> diskon 10% = 1.500.000
-- ---------------------------------------------------------------------
START TRANSACTION;

INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai,
                       total_harga, diskon, total_bayar)
VALUES ('TRX005', '2026-11-10 09:30:00', 'PLG005', 'PGW002',
        15000000.00, 1500000.00, 13500000.00);

INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX005', 'PRD001', 1, 14500000.00, 14500000.00),
       ('TRX005', 'PRD002', 2,   250000.00,   500000.00);

UPDATE produk SET stok = stok - 1 WHERE id_produk = 'PRD001';
UPDATE produk SET stok = stok - 2 WHERE id_produk = 'PRD002';

INSERT INTO log_stok (id_produk, jumlah_perubahan, tipe_transaksi, keterangan, tanggal)
VALUES ('PRD001', -1, 'KELUAR', 'Pengurangan stok dari TRX005', '2026-11-10 09:30:00'),
       ('PRD002', -2, 'KELUAR', 'Pengurangan stok dari TRX005', '2026-11-10 09:30:00');

COMMIT;

              -- Hasil Dari Langkah 2 (transaksi tersimpan permanen) ---
SELECT * FROM penjualan        WHERE id_penjualan = 'TRX005';
SELECT * FROM detail_penjualan WHERE id_penjualan = 'TRX005';
-- Harapan: stok PRD001 turun 1 (15 -> 14), stok PRD002 turun 2 (50 -> 48)
SELECT id_produk, stok FROM produk WHERE id_produk IN ('PRD001','PRD002');
SELECT * FROM log_stok WHERE keterangan = 'Pengurangan stok dari TRX005';

-- ---------------------------------------------------------------------
-- LANGKAH 3 : SKENARIO B - TRANSAKSI GAGAL (START TRANSACTION + ROLLBACK)
-- Pelanggan PLG002 ingin membeli 5 unit Smart TV (PRD006),
-- padahal stok hanya 2 unit.
-- ---------------------------------------------------------------------
START TRANSACTION;

INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai,
                       total_harga, diskon, total_bayar)
VALUES ('TRX006', '2026-11-10 13:00:00', 'PLG002', 'PGW002',
        42500000.00, 4250000.00, 38250000.00);

INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX006', 'PRD006', 5, 8500000.00, 42500000.00);

UPDATE produk SET stok = stok - 5 WHERE id_produk = 'PRD006';

              -- Hasil Dari Langkah 3 (SEBELUM ROLLBACK: stok menjadi -3) ---
SELECT id_produk, stok,
       IF(stok < 0, 'TIDAK VALID: stok negatif, batalkan!', 'valid') AS status
FROM   produk WHERE id_produk = 'PRD006';

ROLLBACK;

              -- Hasil Dari Langkah 3 (SESUDAH ROLLBACK) ---
SELECT id_produk, stok FROM produk WHERE id_produk = 'PRD006';                        -- kembali 2
SELECT COUNT(*) AS jumlah_trx006 FROM penjualan        WHERE id_penjualan = 'TRX006'; -- 0
SELECT COUNT(*) AS jumlah_detail FROM detail_penjualan WHERE id_penjualan = 'TRX006'; -- 0

-- ---------------------------------------------------------------------
-- LANGKAH 4 : SKENARIO C - PEMBATALAN SEBAGIAN
-- (SAVEPOINT, ROLLBACK TO SAVEPOINT, RELEASE SAVEPOINT)
-- Pelanggan PLG003 membeli 3 Flashdisk (PRD008), lalu menambah 1 Webcam
-- (PRD010) tetapi membatalkannya. Flashdisk tetap dibeli.
-- ---------------------------------------------------------------------
START TRANSACTION;

INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai,
                       total_harga, diskon, total_bayar)
VALUES ('TRX007', '2026-11-11 10:00:00', 'PLG003', 'PGW002', 0, 0, 0);

INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX007', 'PRD008', 3, 85000.00, 255000.00);
UPDATE produk SET stok = stok - 3 WHERE id_produk = 'PRD008';
INSERT INTO log_stok (id_produk, jumlah_perubahan, tipe_transaksi, keterangan, tanggal)
VALUES ('PRD008', -3, 'KELUAR', 'Pengurangan stok dari TRX007', '2026-11-11 10:00:00');

-- Titik aman: langkah flashdisk dianggap benar
SAVEPOINT sp_flashdisk;

-- Menambah webcam (nanti dibatalkan)
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX007', 'PRD010', 1, 950000.00, 950000.00);
UPDATE produk SET stok = stok - 1 WHERE id_produk = 'PRD010';
INSERT INTO log_stok (id_produk, jumlah_perubahan, tipe_transaksi, keterangan, tanggal)
VALUES ('PRD010', -1, 'KELUAR', 'Pengurangan stok dari TRX007', '2026-11-11 10:00:00');

              -- Hasil Dari Langkah 4 (SEBELUM rollback sebagian: 2 baris detail) ---
SELECT * FROM detail_penjualan WHERE id_penjualan = 'TRX007';
SELECT id_produk, stok FROM produk WHERE id_produk IN ('PRD008','PRD010');

-- Batalkan HANYA langkah webcam, transaksi tetap berjalan
ROLLBACK TO SAVEPOINT sp_flashdisk;

              -- Hasil Dari Langkah 4 (SESUDAH rollback sebagian: tinggal flashdisk) ---
SELECT * FROM detail_penjualan WHERE id_penjualan = 'TRX007';
SELECT id_produk, stok FROM produk WHERE id_produk IN ('PRD008','PRD010');

-- Savepoint sudah tidak diperlukan
RELEASE SAVEPOINT sp_flashdisk;

-- Hitung ulang header dari detail yang masih berlaku
SET @total  := (SELECT SUM(subtotal) FROM detail_penjualan WHERE id_penjualan = 'TRX007');
SET @diskon := IF(@total >= 1000000, @total * 0.10, 0);
UPDATE penjualan
SET    total_harga = @total,
       diskon      = @diskon,
       total_bayar = @total - @diskon
WHERE  id_penjualan = 'TRX007';

COMMIT;

              -- Hasil Dari Langkah 4 (hasil akhir) ---
SELECT * FROM penjualan        WHERE id_penjualan = 'TRX007'; -- total 255.000, diskon 0
SELECT * FROM detail_penjualan WHERE id_penjualan = 'TRX007'; -- hanya PRD008
-- Harapan: PRD008 turun 3 (100 -> 97), PRD010 tetap 25
SELECT id_produk, stok FROM produk WHERE id_produk IN ('PRD008','PRD010');
SELECT * FROM log_stok WHERE keterangan = 'Pengurangan stok dari TRX007'; -- hanya PRD008

-- ---------------------------------------------------------------------
-- LANGKAH 5 : RINGKASAN HASIL AKHIR
-- Harapan: TRX001-TRX005 dan TRX007 ada, TRX006 TIDAK ada.
-- (Nomor AUTO_INCREMENT boleh melompat karena baris yang di-rollback
--  tetap memakai nomor urut. Itu normal.)
-- ---------------------------------------------------------------------
SELECT id_penjualan, tanggal, id_pelanggan, total_harga, diskon, total_bayar
FROM   penjualan ORDER BY id_penjualan;
