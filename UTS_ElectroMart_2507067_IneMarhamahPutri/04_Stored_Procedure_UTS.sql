-- =====================================================================
-- UTS PRAKTIKUM - ElectroMart
-- Nama	   : Ine Marhamah Putri
-- TUGAS 4 : IMPLEMENTASI STORED PROCEDURE
-- Jalankan sebagai root (Alt+X)
-- Prasyarat : 01 dan 02 sudah dijalankan
--
-- Catatan DBeaver: file ini memakai DELIMITER $$ agar tanda ; di dalam
-- procedure tidak memotong perintah. Jika DBeaver menolak baris DELIMITER,
-- hapus semua baris DELIMITER lalu ganti tiap $$ menjadi ;
-- --------------------------------------------------------------------
-- LANGKAH 1 : BUAT 3 STORED PROCEDURE
-- ---------------------------------------------------------------------
USE electromart;

DROP PROCEDURE IF EXISTS SP_Tampil_Produk;
DROP PROCEDURE IF EXISTS SP_Tambah_Produk;
DROP PROCEDURE IF EXISTS SP_Ubah_Harga;

DELIMITER $$

-- Procedure 1 : SP_Tampil_Produk (tanpa parameter)
-- FUNGSI    : menampilkan seluruh data produk (id, nama, kategori, harga, stok).
-- MANFAAT   : pegawai cukup CALL, tidak perlu menulis SELECT berulang kali.
CREATE PROCEDURE SP_Tampil_Produk()
BEGIN
    SELECT id_produk, nama_produk, kategori, harga, stok
    FROM   produk
    ORDER  BY id_produk;
END$$

-- Procedure 2 : SP_Tambah_Produk (5 parameter IN)
-- FUNGSI    : menambahkan produk baru memakai parameter id, nama, kategori,
--             harga, dan stok awal. Menolak harga <= 0 dan stok negatif.
-- MANFAAT   : validasi terpusat, data produk selalu masuk dengan aturan sama.
CREATE PROCEDURE SP_Tambah_Produk(
    IN p_id_produk   VARCHAR(10),
    IN p_nama_produk VARCHAR(100),
    IN p_kategori    VARCHAR(50),
    IN p_harga       DECIMAL(12,2),
    IN p_stok        INT
)
BEGIN
    IF p_harga IS NULL OR p_harga <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Harga produk harus lebih dari 0';
    END IF;

    IF p_stok IS NULL OR p_stok < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Stok awal tidak boleh negatif';
    END IF;

    INSERT INTO produk (id_produk, nama_produk, kategori, harga, stok)
    VALUES (p_id_produk, p_nama_produk, p_kategori, p_harga, p_stok);

    SELECT CONCAT('Produk ', p_id_produk, ' berhasil ditambahkan') AS pesan;
END$$

-- Procedure 3 : SP_Ubah_Harga (2 parameter IN)
-- FUNGSI    : mengubah harga produk berdasarkan ID produk dan harga baru.
--             Menolak harga baru <= 0 dan ID produk yang tidak ada.
-- MANFAAT   : harga hanya diubah lewat jalur yang tervalidasi; hasilnya
--             menampilkan harga lama dan harga baru sebagai bukti.
CREATE PROCEDURE SP_Ubah_Harga(
    IN p_id_produk  VARCHAR(10),
    IN p_harga_baru DECIMAL(12,2)
)
BEGIN
    DECLARE v_ada        INT DEFAULT 0;
    DECLARE v_harga_lama DECIMAL(12,2);

    IF p_harga_baru IS NULL OR p_harga_baru <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Harga baru harus lebih dari 0';
    END IF;

    SELECT COUNT(*) INTO v_ada FROM produk WHERE id_produk = p_id_produk;
    IF v_ada = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Produk tidak ditemukan';
    END IF;

    SELECT harga INTO v_harga_lama FROM produk WHERE id_produk = p_id_produk;

    UPDATE produk SET harga = p_harga_baru WHERE id_produk = p_id_produk;

    SELECT p_id_produk  AS id_produk,
           v_harga_lama AS harga_lama,
           p_harga_baru AS harga_baru;
END$$

DELIMITER ;

              -- Hasil Dari Langkah 1 (bukti procedure terdaftar) ---
SHOW PROCEDURE STATUS WHERE Db = 'electromart';

-- ---------------------------------------------------------------------
-- LANGKAH 2 : PANGGIL PROCEDURE DENGAN CALL (data berbeda)
-- ---------------------------------------------------------------------

-- Uji SP_Tampil_Produk (kondisi awal: 10 produk)
CALL SP_Tampil_Produk();

-- Uji SP_Tambah_Produk : dua produk berbeda
CALL SP_Tambah_Produk('PRD011', 'Speaker JBL Flip 6',        'Audio',     2000000.00, 20);
CALL SP_Tambah_Produk('PRD012', 'Power Bank Anker 20000mAh', 'Aksesoris',  650000.00, 30);

              -- Hasil Dari Langkah 2 (bukti perubahan data: 12 produk) ---
CALL SP_Tampil_Produk();

-- Uji SP_Ubah_Harga : dua produk berbeda (memakai produk baru agar harga
-- produk lama yang dipakai tugas lain tidak berubah)
CALL SP_Ubah_Harga('PRD011', 1899000.00);
CALL SP_Ubah_Harga('PRD012',  675000.00);

              -- Hasil Dari Langkah 2 (bukti perubahan harga) ---
SELECT id_produk, nama_produk, harga FROM produk WHERE id_produk IN ('PRD011','PRD012');

-- Uji penolakan (opsional; hilangkan tanda -- untuk mencoba):
-- CALL SP_Ubah_Harga('PRD999', 100000.00);                -- error: Produk tidak ditemukan
-- CALL SP_Ubah_Harga('PRD011', -5.00);                    -- error: Harga baru harus lebih dari 0
-- CALL SP_Tambah_Produk('PRD011','Dobel','Audio',1000,1); -- error: Duplicate entry

-- ---------------------------------------------------------------------
-- LANGKAH 3 : DROP PROCEDURE (bukti penguasaan perintah pengelolaan)
-- ---------------------------------------------------------------------
DROP PROCEDURE SP_Ubah_Harga;

              -- Hasil Dari Langkah 3 (SP_Ubah_Harga tidak ada lagi di daftar) ---
SHOW PROCEDURE STATUS WHERE Db = 'electromart';
-- (CALL SP_Ubah_Harga(...) sekarang menghasilkan error
--  "PROCEDURE electromart.SP_Ubah_Harga does not exist")

-- ---------------------------------------------------------------------
-- LANGKAH 4 : BUAT ULANG SP_Ubah_Harga agar sistem tetap lengkap
-- ---------------------------------------------------------------------
DELIMITER $$
CREATE PROCEDURE SP_Ubah_Harga(
    IN p_id_produk  VARCHAR(10),
    IN p_harga_baru DECIMAL(12,2)
)
BEGIN
    DECLARE v_ada        INT DEFAULT 0;
    DECLARE v_harga_lama DECIMAL(12,2);

    IF p_harga_baru IS NULL OR p_harga_baru <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Harga baru harus lebih dari 0';
    END IF;

    SELECT COUNT(*) INTO v_ada FROM produk WHERE id_produk = p_id_produk;
    IF v_ada = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Produk tidak ditemukan';
    END IF;

    SELECT harga INTO v_harga_lama FROM produk WHERE id_produk = p_id_produk;

    UPDATE produk SET harga = p_harga_baru WHERE id_produk = p_id_produk;

    SELECT p_id_produk  AS id_produk,
           v_harga_lama AS harga_lama,
           p_harga_baru AS harga_baru;
END$$
DELIMITER ;

              -- Hasil Dari Langkah 4 ---
SHOW PROCEDURE STATUS WHERE Db = 'electromart';

-- ---------------------------------------------------------------------
-- LANGKAH 5 : HAK AKSES PROCEDURE (menghubungkan Tugas 2 dengan Tugas 4)
-- Pegawai penjualan dan gudang boleh melihat produk lewat procedure.
-- Menambah produk dan mengubah harga hanya untuk role_admin.
-- ---------------------------------------------------------------------
GRANT EXECUTE ON PROCEDURE electromart.SP_Tampil_Produk TO role_penjualan, role_gudang;
