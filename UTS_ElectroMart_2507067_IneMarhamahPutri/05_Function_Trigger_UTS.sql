-- =====================================================================
-- UTS PRAKTIKUM - ElectroMart
-- Nama	   : Ine Marhamah Putri
-- TUGAS 5 : IMPLEMENTASI STORED FUNCTION DAN TRIGGER
-- Jalankan sebagai root (Alt+X)
-- Prasyarat : 01 dan 03 sudah dijalankan (03 harus SEBELUM file ini)
--
-- Catatan DBeaver:
--  * LANGKAH 1-2 memakai DELIMITER $$. Jika ditolak, hapus baris DELIMITER
--    lalu ganti tiap $$ menjadi ;
--  * LANGKAH 4 berisi uji yang SENGAJA ditolak. Saat DBeaver menampilkan
--    dialog error, pilih "Skip". Pesan error itu adalah buktinya.
--    Tiap uji tertolak dibungkus START TRANSACTION ... ROLLBACK.
-- --------------------------------------------------------------------
-- LANGKAH 1 : BUAT 2 STORED FUNCTION
-- (DETERMINISTIC wajib karena binary logging MySQL 8 aktif secara default)
-- ---------------------------------------------------------------------
USE electromart;

DROP TRIGGER  IF EXISTS validasi_penjualan;
DROP TRIGGER  IF EXISTS update_stok_penjualan;
DROP TRIGGER  IF EXISTS hitung_header_penjualan;
DROP FUNCTION IF EXISTS hitung_total;
DROP FUNCTION IF EXISTS hitung_diskon;

DELIMITER $$

-- Total = Harga Satuan x Jumlah
CREATE FUNCTION hitung_total(p_harga_satuan DECIMAL(12,2), p_jumlah INT)
RETURNS DECIMAL(12,2)
DETERMINISTIC
BEGIN
    RETURN p_harga_satuan * p_jumlah;
END$$

-- Diskon = 10% x Total bila Total >= Rp1.000.000, selain itu 0
CREATE FUNCTION hitung_diskon(p_total DECIMAL(12,2))
RETURNS DECIMAL(12,2)
DETERMINISTIC
BEGIN
    IF p_total >= 1000000 THEN
        RETURN ROUND(p_total * 0.10, 2);
    END IF;
    RETURN 0;
END$$

DELIMITER ;

              -- Hasil Dari Langkah 1 (uji function langsung) ---
SELECT hitung_total(14500000, 1)  AS total_1_laptop,   -- 14500000.00
       hitung_total(250000, 2)    AS total_2_mouse,    --   500000.00
       hitung_diskon(999999.99)   AS diskon_di_bawah,  --        0.00
       hitung_diskon(1000000)     AS diskon_tepat_1jt, --   100000.00
       hitung_diskon(15000000)    AS diskon_15jt;      --  1500000.00

-- ---------------------------------------------------------------------
-- LANGKAH 2 : BUAT 3 TRIGGER (semuanya pada tabel detail_penjualan)
--   BEFORE INSERT : validasi_penjualan      -> memeriksa & menolak data tidak valid
--   AFTER  INSERT : update_stok_penjualan   -> kurangi stok + catat log_stok
--   AFTER  INSERT : hitung_header_penjualan -> hitung total, diskon, total bayar
--                                              pada tabel penjualan (memakai function)
-- ---------------------------------------------------------------------
DELIMITER $$

CREATE TRIGGER validasi_penjualan
BEFORE INSERT ON detail_penjualan
FOR EACH ROW
BEGIN
    DECLARE v_ada   INT DEFAULT 0;
    DECLARE v_harga DECIMAL(12,2);
    DECLARE v_stok  INT;

    -- 1) produk harus terdaftar
    SELECT COUNT(*) INTO v_ada FROM produk WHERE id_produk = NEW.id_produk;
    IF v_ada = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validasi gagal: produk tidak terdaftar';
    END IF;

    -- 2) jumlah harus lebih dari nol
    IF NEW.jumlah IS NULL OR NEW.jumlah <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validasi gagal: jumlah pembelian harus lebih dari 0';
    END IF;

    -- ambil harga dan stok; FOR UPDATE mengunci baris produk selama
    -- transaksi berjalan agar dua pembeli tidak mengambil stok yang sama
    SELECT harga, stok INTO v_harga, v_stok
    FROM   produk
    WHERE  id_produk = NEW.id_produk
    FOR UPDATE;

    -- 3) harga satuan harus valid dan sesuai harga produk
    IF NEW.harga_satuan IS NULL OR NEW.harga_satuan <= 0
       OR NEW.harga_satuan <> v_harga THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validasi gagal: harga satuan tidak valid atau tidak sesuai harga produk';
    END IF;

    -- 4) stok harus mencukupi
    IF v_stok < NEW.jumlah THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Validasi gagal: stok tidak mencukupi';
    END IF;

    -- subtotal selalu dihitung ulang oleh function
    SET NEW.subtotal = hitung_total(NEW.harga_satuan, NEW.jumlah);
END$$

CREATE TRIGGER update_stok_penjualan
AFTER INSERT ON detail_penjualan
FOR EACH ROW
BEGIN
    UPDATE produk
    SET    stok = stok - NEW.jumlah
    WHERE  id_produk = NEW.id_produk;

    INSERT INTO log_stok (id_produk, jumlah_perubahan, tipe_transaksi, keterangan, tanggal)
    VALUES (NEW.id_produk, -NEW.jumlah, 'KELUAR',
            CONCAT('Pengurangan stok dari ', NEW.id_penjualan), NOW());
END$$

CREATE TRIGGER hitung_header_penjualan
AFTER INSERT ON detail_penjualan
FOR EACH ROW
FOLLOWS update_stok_penjualan
BEGIN
    DECLARE v_total  DECIMAL(12,2);
    DECLARE v_diskon DECIMAL(12,2);

    SELECT COALESCE(SUM(subtotal), 0) INTO v_total
    FROM   detail_penjualan
    WHERE  id_penjualan = NEW.id_penjualan;

    SET v_diskon = hitung_diskon(v_total);

    UPDATE penjualan
    SET    total_harga = v_total,
           diskon      = v_diskon,
           total_bayar = v_total - v_diskon
    WHERE  id_penjualan = NEW.id_penjualan;
END$$

DELIMITER ;

              -- Hasil Dari Langkah 2 (bukti function dan trigger terdaftar) ---
SHOW FUNCTION STATUS WHERE Db = 'electromart';
SHOW TRIGGERS FROM electromart;

-- ---------------------------------------------------------------------
-- LANGKAH 3 : STOK SEBELUM PENGUJIAN (catat nilainya untuk dibandingkan)
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 3 ---
SELECT id_produk, nama_produk, harga, stok
FROM   produk
WHERE  id_produk IN ('PRD002','PRD006','PRD007','PRD008')
ORDER  BY id_produk;

-- ---------------------------------------------------------------------
-- LANGKAH 4 : PENGUJIAN SISTEM
-- ---------------------------------------------------------------------

-- Uji 1 + Uji 6 : pembelian VALID, jumlah tersedia, TIDAK memenuhi syarat diskon
-- 5 Flashdisk x 85.000 = 425.000 (< 1 juta) -> diskon 0, bayar 425.000
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX010', NOW(), 'PLG005', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX010', 'PRD008', 5, 85000.00, hitung_total(85000.00, 5));
COMMIT;

SELECT * FROM penjualan        WHERE id_penjualan = 'TRX010'; -- 425000 | 0 | 425000
SELECT * FROM detail_penjualan WHERE id_penjualan = 'TRX010';

-- Uji 5 : transaksi MEMENUHI syarat diskon
-- 1 Headphone x 4.499.000 -> diskon 449.900 -> bayar 4.049.100
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX011', NOW(), 'PLG001', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX011', 'PRD007', 1, 4499000.00, hitung_total(4499000.00, 1));
COMMIT;

SELECT * FROM penjualan WHERE id_penjualan = 'TRX011'; -- 4499000 | 449900 | 4049100

-- Uji 5b : batas tepat Rp1.000.000 (>= berlaku)
-- 4 Mouse x 250.000 = 1.000.000 -> diskon 100.000 -> bayar 900.000
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX012', NOW(), 'PLG002', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX012', 'PRD002', 4, 250000.00, hitung_total(250000.00, 4));
COMMIT;

SELECT * FROM penjualan WHERE id_penjualan = 'TRX012'; -- 1000000 | 100000 | 900000

-- Uji 2 : jumlah MELEBIHI stok (Smart TV stok 2, beli 5)
-- Harapan: ERROR "Validasi gagal: stok tidak mencukupi"
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX020', NOW(), 'PLG003', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX020', 'PRD006', 5, 8500000.00, hitung_total(8500000.00, 5));
ROLLBACK;

-- Uji 3a : jumlah NOL
-- Harapan: ERROR "Validasi gagal: jumlah pembelian harus lebih dari 0"
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX021', NOW(), 'PLG003', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX021', 'PRD002', 0, 250000.00, 0);
ROLLBACK;

-- Uji 3b : jumlah NEGATIF
-- Harapan: ERROR "Validasi gagal: jumlah pembelian harus lebih dari 0"
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX022', NOW(), 'PLG003', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX022', 'PRD002', -3, 250000.00, -750000.00);
ROLLBACK;

-- Uji 4 : produk TIDAK TERDAFTAR
-- Harapan: ERROR "Validasi gagal: produk tidak terdaftar"
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX023', NOW(), 'PLG003', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX023', 'PRD999', 1, 100000.00, hitung_total(100000.00, 1));
ROLLBACK;

-- Uji 4b (tambahan) : HARGA tidak sesuai harga produk
-- Harapan: ERROR "Validasi gagal: harga satuan tidak valid ..."
START TRANSACTION;
INSERT INTO penjualan (id_penjualan, tanggal, id_pelanggan, id_pegawai)
VALUES ('TRX024', NOW(), 'PLG003', 'PGW002');
INSERT INTO detail_penjualan (id_penjualan, id_produk, jumlah, harga_satuan, subtotal)
VALUES ('TRX024', 'PRD002', 1, 1.00, hitung_total(1.00, 1));
ROLLBACK;

-- Pengaman: pastikan tidak ada transaksi yang masih terbuka
ROLLBACK;

-- ---------------------------------------------------------------------
-- LANGKAH 5 : BUKTI HASIL
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 5 ---

-- Transaksi tidak valid DITOLAK: hasil harus KOSONG (0 baris)
SELECT id_penjualan FROM penjualan
WHERE  id_penjualan IN ('TRX020','TRX021','TRX022','TRX023','TRX024');

-- Stok berkurang OTOMATIS (bandingkan dengan Langkah 3)
-- Harapan: PRD008 turun 5, PRD007 turun 1, PRD002 turun 4, PRD006 tidak berubah
SELECT id_produk, nama_produk, stok
FROM   produk
WHERE  id_produk IN ('PRD002','PRD006','PRD007','PRD008')
ORDER  BY id_produk;

-- Perubahan stok tercatat di log_stok
SELECT id_log, id_produk, jumlah_perubahan, tipe_transaksi, keterangan, tanggal
FROM   log_stok
WHERE  keterangan IN ('Pengurangan stok dari TRX010',
                      'Pengurangan stok dari TRX011',
                      'Pengurangan stok dari TRX012')
ORDER  BY id_log;

-- Total, diskon, dan total bayar semua transaksi dihitung benar (harapan: semua OK)
SELECT p.id_penjualan,
       p.total_harga,
       SUM(d.subtotal)                AS jumlah_subtotal_detail,
       p.diskon,
       hitung_diskon(p.total_harga)   AS diskon_seharusnya,
       p.total_bayar,
       p.total_harga - p.diskon       AS bayar_seharusnya,
       IF(p.total_harga = SUM(d.subtotal)
          AND p.diskon  = hitung_diskon(p.total_harga)
          AND p.total_bayar = p.total_harga - p.diskon, 'OK', 'SELISIH') AS status_cek
FROM   penjualan p
JOIN   detail_penjualan d ON d.id_penjualan = p.id_penjualan
GROUP  BY p.id_penjualan, p.total_harga, p.diskon, p.total_bayar
ORDER  BY p.id_penjualan;
