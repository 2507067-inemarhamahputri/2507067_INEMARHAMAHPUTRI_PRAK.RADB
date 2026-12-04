-- =====================================================================
-- PRAKTIKUM REKAYASA & ARSITEKTUR BASIS DATA - PERTEMUAN 9
-- Nama    : Ine Marhamah Putri
-- NIM     : 2507067
-- TUGAS TERSTRUKTUR : Optimasi Dasbor Rekap Nilai Mahasiswa (Skema University)
-- ---------------------------------------------------------------------
-- LANGKAH 1 : BERSIHKAN OBJEK LAMA DAN BUAT TABEL
-- ---------------------------------------------------------------------
DROP MATERIALIZED VIEW IF EXISTS mv_rekap_ipk_jurusan;
DROP VIEW IF EXISTS v_rekap_ipk_jurusan;
DROP TABLE IF EXISTS grade_report, course, student CASCADE;

CREATE TABLE student (
    student_id  SERIAL PRIMARY KEY,
    student_name VARCHAR(60) NOT NULL,
    major       VARCHAR(10)  NOT NULL,
    entry_year  INT          NOT NULL
);

CREATE TABLE course (
    course_id   SERIAL PRIMARY KEY,
    course_name VARCHAR(60) NOT NULL,
    credits     INT         NOT NULL
);

CREATE TABLE grade_report (
    report_id   SERIAL PRIMARY KEY,
    student_id  INT REFERENCES student(student_id),
    course_id   INT REFERENCES course(course_id),
    semester    VARCHAR(10) NOT NULL,
    score       NUMERIC(5,2) NOT NULL
);

-- ---------------------------------------------------------------------
-- LANGKAH 2 : ISI DATA (student 1.000, course 50, grade_report 50.000)
-- Jurusan: CS, IS, SE, DS, EE (masing-masing 200 mahasiswa)
-- ---------------------------------------------------------------------
INSERT INTO student (student_name, major, entry_year)
SELECT 'Mahasiswa ' || i,
       (ARRAY['CS','IS','SE','DS','EE'])[(i % 5) + 1],
       2021 + (i % 4)
FROM generate_series(1, 1000) AS i;

INSERT INTO course (course_name, credits)
SELECT 'Mata Kuliah ' || i, 2 + (i % 3)
FROM generate_series(1, 50) AS i;

INSERT INTO grade_report (student_id, course_id, semester, score)
SELECT ((i * 7) % 1000) + 1,
       (i % 50) + 1,
       (ARRAY['2024-1','2024-2','2025-1','2025-2'])[(i % 4) + 1],
       40 + ((i * 13) % 61)
FROM generate_series(1, 50000) AS i;

-- Perbarui statistik agar estimasi planner akurat
ANALYZE student;
ANALYZE course;
ANALYZE grade_report;

              -- Hasil Dari Langkah 2 (verifikasi jumlah baris: 1000 / 50 / 50000) ---
SELECT (SELECT COUNT(*) FROM student)      AS total_student,
       (SELECT COUNT(*) FROM course)       AS total_course,
       (SELECT COUNT(*) FROM grade_report) AS total_grade_report;

-- ---------------------------------------------------------------------
-- LANGKAH 3 : STANDARD VIEW v_rekap_ipk_jurusan
-- Jumlah nilai masuk (COUNT) dan rata-rata nilai (AVG) per jurusan
-- dan semester.
-- ---------------------------------------------------------------------
CREATE VIEW v_rekap_ipk_jurusan AS
SELECT s.major,
       g.semester,
       COUNT(g.report_id)      AS jumlah_nilai,
       ROUND(AVG(g.score), 2)  AS rata_rata_nilai
FROM   student s
JOIN   grade_report g ON g.student_id = s.student_id
GROUP  BY s.major, g.semester;

              -- Hasil Dari Langkah 3 (isi view) ---
SELECT * FROM v_rekap_ipk_jurusan ORDER BY major, semester;

-- ---------------------------------------------------------------------
-- LANGKAH 4 : BASELINE - EXPLAIN ANALYZE PADA STANDARD VIEW
-- CATAT : Execution Time (ms), Total Cost (angka kedua pada "cost=a..b"
--         di baris paling atas), dan Rows yang dipindai.
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 4 (BASELINE: SEBELUM optimasi) ---
EXPLAIN ANALYZE
SELECT * FROM v_rekap_ipk_jurusan WHERE major = 'CS';

-- (opsional) tampilan lebih lengkap dengan jumlah buffer
-- EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM v_rekap_ipk_jurusan WHERE major = 'CS';

-- ---------------------------------------------------------------------
-- LANGKAH 5 : OPTIMASI - MATERIALIZED VIEW + INDEKS PADA KOLOM major
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_rekap_ipk_jurusan AS
SELECT s.major,
       g.semester,
       COUNT(g.report_id)      AS jumlah_nilai,
       ROUND(AVG(g.score), 2)  AS rata_rata_nilai
FROM   student s
JOIN   grade_report g ON g.student_id = s.student_id
GROUP  BY s.major, g.semester;

CREATE INDEX idx_mv_rekap_ipk_major ON mv_rekap_ipk_jurusan (major);
ANALYZE mv_rekap_ipk_jurusan;

              -- Hasil Dari Langkah 5 (isi MV harus sama dengan view) ---
SELECT * FROM mv_rekap_ipk_jurusan ORDER BY major, semester;

-- ---------------------------------------------------------------------
-- LANGKAH 6 : EXPLAIN ANALYZE SETELAH OPTIMASI
-- ---------------------------------------------------------------------
              -- Hasil Dari Langkah 6 (SESUDAH optimasi) ---
EXPLAIN ANALYZE
SELECT * FROM mv_rekap_ipk_jurusan WHERE major = 'CS';

-- ---------------------------------------------------------------------
-- LANGKAH 7 : UJI SINKRONISASI (REFRESH)
-- Data baru ditambahkan, MV belum berubah sampai di-REFRESH.
-- ---------------------------------------------------------------------
INSERT INTO grade_report (student_id, course_id, semester, score)
VALUES (5, 1, '2025-2', 100);   -- student_id 5 berjurusan CS

              -- Hasil Dari Langkah 7a (view standar langsung berubah) ---
SELECT * FROM v_rekap_ipk_jurusan  WHERE major = 'CS' AND semester = '2025-2';
              -- Hasil Dari Langkah 7b (MV belum berubah) ---
SELECT * FROM mv_rekap_ipk_jurusan WHERE major = 'CS' AND semester = '2025-2';

REFRESH MATERIALIZED VIEW mv_rekap_ipk_jurusan;

              -- Hasil Dari Langkah 7c (setelah REFRESH, angka kembali sama) ---
SELECT * FROM v_rekap_ipk_jurusan  WHERE major = 'CS' AND semester = '2025-2';
SELECT * FROM mv_rekap_ipk_jurusan WHERE major = 'CS' AND semester = '2025-2';

