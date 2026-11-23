-- =====================================================================
-- UTS PRAKTIKUM - ElectroMart
-- Nama	   : Ine Marhamah Putri
-- TUGAS 2 : KONFIGURASI HAK AKSES BERBASIS ROLE
-- Jalankan sebagai root (akun admin MySQL dari DBngin)
-- Prasyarat : 01_Indexing_UTS.sql sudah dijalankan
-- --------------------------------------------------------------------
-- LANGKAH 1 : CREATE ROLE
-- ---------------------------------------------------------------------
USE electromart;

-- Bersihkan sisa percobaan lama (supaya script bisa dijalankan ulang)
DROP USER IF EXISTS 'andi_admin'@'%', 'maya_sales'@'%',
                    'eko_gudang'@'%', 'hendra_manajer'@'%';
DROP ROLE IF EXISTS role_admin, role_penjualan, role_gudang, role_manajer;

CREATE ROLE role_admin, role_penjualan, role_gudang, role_manajer;

-- ---------------------------------------------------------------------
-- LANGKAH 2 : GRANT (hak akses diberikan ke ROLE, bukan ke user)
-- ---------------------------------------------------------------------

-- role_admin : mengelola seluruh objek dan data database electromart
GRANT ALL PRIVILEGES ON electromart.* TO role_admin;

-- role_penjualan : melihat produk dan pelanggan, menginput transaksi
GRANT SELECT ON electromart.produk    TO role_penjualan;
GRANT SELECT ON electromart.pelanggan TO role_penjualan;
GRANT SELECT, INSERT, UPDATE, DELETE ON electromart.penjualan TO role_penjualan;
GRANT SELECT, INSERT ON electromart.detail_penjualan          TO role_penjualan;

-- role_gudang : melihat produk, memperbarui stok, mencatat log stok
GRANT SELECT, UPDATE ON electromart.produk   TO role_gudang;
GRANT SELECT, INSERT ON electromart.log_stok TO role_gudang;

-- role_manajer : melihat produk dan data penjualan
-- (di Tugas 6 dipersempit menjadi hanya boleh membaca View)
GRANT SELECT ON electromart.produk    TO role_manajer;
GRANT SELECT ON electromart.penjualan TO role_manajer;

              -- Hasil Dari Langkah 1-2 (SEBELUM REVOKE) ---
SHOW GRANTS FOR role_penjualan;
SHOW GRANTS FOR role_gudang;

-- ---------------------------------------------------------------------
-- LANGKAH 3 : REVOKE (mencabut hak yang berlebihan)
-- ---------------------------------------------------------------------

-- Pegawai penjualan hanya boleh MENAMBAH transaksi, bukan mengubah
-- atau menghapus transaksi yang sudah tercatat.
REVOKE UPDATE, DELETE ON electromart.penjualan FROM role_penjualan;

-- Pegawai gudang tidak boleh mengubah harga/nama produk. UPDATE pada
-- seluruh kolom dicabut, lalu diberikan lagi HANYA untuk kolom stok.
REVOKE UPDATE ON electromart.produk FROM role_gudang;
GRANT UPDATE (stok) ON electromart.produk TO role_gudang;

              -- Hasil Dari Langkah 3 (SESUDAH REVOKE) ---
SHOW GRANTS FOR role_penjualan;
SHOW GRANTS FOR role_gudang;
SHOW GRANTS FOR role_manajer;
SHOW GRANTS FOR role_admin;

-- ---------------------------------------------------------------------
-- LANGKAH 4 : BUAT AKUN PENGGUNA (satu akun untuk setiap pegawai)
-- Host '%' dipakai supaya bisa login lewat DBeaver. Password hanya
-- untuk praktikum.
-- ---------------------------------------------------------------------
CREATE USER 'andi_admin'@'%'     IDENTIFIED BY 'Admin@Mart2026';   -- PGW001
CREATE USER 'maya_sales'@'%'     IDENTIFIED BY 'Sales@Mart2026';   -- PGW002
CREATE USER 'eko_gudang'@'%'     IDENTIFIED BY 'Gudang@Mart2026';  -- PGW003
CREATE USER 'hendra_manajer'@'%' IDENTIFIED BY 'Manajer@Mart2026'; -- PGW004

-- ---------------------------------------------------------------------
-- LANGKAH 5 : HUBUNGKAN PENGGUNA DENGAN ROLE
-- SET DEFAULT ROLE wajib agar role otomatis aktif saat user login.
-- ---------------------------------------------------------------------
GRANT role_admin     TO 'andi_admin'@'%';
GRANT role_penjualan TO 'maya_sales'@'%';
GRANT role_gudang    TO 'eko_gudang'@'%';
GRANT role_manajer   TO 'hendra_manajer'@'%';

SET DEFAULT ROLE role_admin     TO 'andi_admin'@'%';
SET DEFAULT ROLE role_penjualan TO 'maya_sales'@'%';
SET DEFAULT ROLE role_gudang    TO 'eko_gudang'@'%';
SET DEFAULT ROLE role_manajer   TO 'hendra_manajer'@'%';

              -- Hasil Dari Langkah 4-5 ---
-- Hubungan role -> pengguna
SELECT FROM_USER AS nama_role, TO_USER AS nama_pengguna
FROM   mysql.role_edges
WHERE  TO_USER IN ('andi_admin','maya_sales','eko_gudang','hendra_manajer')
ORDER  BY TO_USER;

-- Hak efektif tiap pengguna (hak dari role yang melekat)
SHOW GRANTS FOR 'andi_admin'@'%'     USING role_admin;
SHOW GRANTS FOR 'maya_sales'@'%'     USING role_penjualan;
SHOW GRANTS FOR 'eko_gudang'@'%'     USING role_gudang;
SHOW GRANTS FOR 'hendra_manajer'@'%' USING role_manajer;

-- ---------------------------------------------------------------------
-- LANGKAH 6 : PENGUJIAN HAK AKSES PER PENGGUNA
--
-- SEMUA PERNYATAAN UJI DI BAWAH SENGAJA DIJADIKAN KOMENTAR supaya tidak
-- ikut berjalan sebagai root (uji DROP TABLE bisa benar-benar menghapus
-- tabel produk jika dijalankan sebagai root!).
--
-- Cara pakai:
--   1. Di DBeaver buat koneksi baru per pengguna (host 127.0.0.1, port
--      DBngin, username/password dari LANGKAH 4).
--   2. Salin bagian pengguna itu, blok barisnya, tekan Ctrl+/ untuk
--      membuka komentar, lalu jalankan SATU pernyataan per kali (Ctrl+Enter).
--   3. [BERHASIL] harus jalan. [DITOLAK] harus menghasilkan error
--      "command denied" (ERROR 1142 / 1143) -> itu bukti hak akses bekerja.
--   4. Uji yang mengubah data dibungkus START TRANSACTION ... ROLLBACK.
--   5. Setelah GRANT berubah, putus-sambung koneksi user agar hak terbaru dipakai.
-- Bagian maya_sales, eko_gudang, hendra_manajer sesuai kondisi sebelum Tugas 6.
-- ---------------------------------------------------------------------

-- ===== login sebagai maya_sales (role_penjualan) =====
-- SELECT CURRENT_USER() AS login_sebagai, CURRENT_ROLE() AS role_aktif;
-- [BERHASIL] melihat produk dan pelanggan
-- SELECT * FROM electromart.produk;
-- SELECT * FROM electromart.pelanggan;
-- [BERHASIL] menginput transaksi (dibatalkan dengan ROLLBACK)
-- START TRANSACTION;
-- INSERT INTO electromart.penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
-- VALUES ('TRX090', NOW(), 'PLG001', 'PGW002');
-- ROLLBACK;
-- [DITOLAK] mengubah struktur tabel produk -> ERROR 1142 ALTER denied
-- ALTER TABLE electromart.produk ADD COLUMN catatan VARCHAR(50);
-- [DITOLAK] mengubah / menghapus transaksi (hak sudah di-REVOKE)
-- UPDATE electromart.penjualan SET diskon = 0 WHERE id_penjualan = 'TRX001';
-- DELETE FROM electromart.penjualan WHERE id_penjualan = 'TRX001';
-- [DITOLAK] mengakses log stok -> ERROR 1142 SELECT denied
-- SELECT * FROM electromart.log_stok;

-- ===== login sebagai eko_gudang (role_gudang) =====
-- SELECT CURRENT_USER() AS login_sebagai, CURRENT_ROLE() AS role_aktif;
-- [BERHASIL] membaca produk dan memperbarui stok (dibatalkan dengan ROLLBACK)
-- SELECT id_produk, nama_produk, stok FROM electromart.produk;
-- START TRANSACTION;
-- UPDATE electromart.produk SET stok = stok + 10 WHERE id_produk = 'PRD006';
-- ROLLBACK;
-- [DITOLAK] mengubah harga (hanya kolom stok yang boleh) -> ERROR 1143
-- UPDATE electromart.produk SET harga = 1 WHERE id_produk = 'PRD006';
-- [DITOLAK] melihat transaksi penjualan -> ERROR 1142 SELECT denied
-- SELECT * FROM electromart.penjualan;

-- ===== login sebagai hendra_manajer (role_manajer) =====
-- SELECT CURRENT_USER() AS login_sebagai, CURRENT_ROLE() AS role_aktif;
-- [BERHASIL] melihat produk dan data penjualan
-- SELECT * FROM electromart.produk;
-- SELECT * FROM electromart.penjualan;
-- [DITOLAK] mengubah data -> ERROR 1142
-- UPDATE electromart.produk SET harga = 1 WHERE id_produk = 'PRD001';
-- DELETE FROM electromart.penjualan WHERE id_penjualan = 'TRX001';
-- [DITOLAK] membaca log stok -> ERROR 1142
-- SELECT * FROM electromart.log_stok;

-- ===== login sebagai andi_admin (role_admin) =====
-- SELECT CURRENT_USER() AS login_sebagai, CURRENT_ROLE() AS role_aktif;
-- [BERHASIL] semua operasi
-- SELECT * FROM electromart.pegawai;
-- CREATE TABLE electromart.tes_admin (id INT PRIMARY KEY);
-- DROP TABLE electromart.tes_admin;
