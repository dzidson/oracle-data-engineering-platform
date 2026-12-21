-- Testy etl_file_loader_pkg (źródło POS, plik CSV) wywoływanego przez etl_run_pkg.start_run('EXTRACT_FILE', ...).
-- Warunki wstępne:
--   1. DBA wykonał database/admin/create_directories_etl_files.sql (foldery C:\etl\in i C:\etl\work istnieją),
--   2. wdrożone: migracja V007, etl_file_loader_pkg, etl_run_pkg,
--   3. do C:\etl\in skopiowane pliki (nazwa docelowa <- plik z repo):
--        test_ok.csv            <- data/sales_pos_sample.csv
--        test_ok_b.csv          <- data/sales_pos_sample.csv
--        test_empty.csv         <- data/sales_pos_empty.csv
--        test_bad_structure.csv <- data/sales_pos_bad_structure.csv
-- Po testach: tests/database/etl/data/file_loader_cleanup.sql oraz ręczne usunięcie test_*.csv z C:\etl\in.
-- Każdy blok uruchamiaj osobno; oczekiwany wynik w komentarzu nad blokiem.

-- FL-01 Niepoprawne parametry: oczekiwane ORA-20034 (trzy razy: źródło NULL, nazwa NULL, nazwa ze ścieżką)
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file(NULL, 'test_ok.csv');
END;
/
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', NULL);
END;
/
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', '..\test_ok.csv');
END;
/

-- FL-02 Nieznane źródło: oczekiwane ORA-20030
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('NIE_ISTNIEJE', 'test_ok.csv');
END;
/

-- FL-03 Brak pliku w inbox: oczekiwane ORA-20031, brak wiersza w t_etl_load
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'test_nie_ma_takiego_pliku.csv');
END;
/

-- FL-04 Rejestracja pliku: oczekiwane load_id >= 100; w t_etl_load jeden wiersz, file_size = rozmiar pliku w bajtach
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'test_ok.csv');
END;
/
SELECT l.load_id, l.source_system, l.file_name, l.file_size FROM t_etl_load l WHERE l.file_name = 'test_ok.csv';

-- FL-05 Ten sam plik drugi raz: oczekiwane ORA-20032, nadal jeden wiersz w t_etl_load
DECLARE
    v_load_id NUMBER;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'test_ok.csv');
END;
/

-- FL-06 Wczytanie pliku: oczekiwane SUCCESS w t_etl_run_hist, 13 wierszy w stg_sales_raw dla tego load_id
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    SELECT l.load_id INTO v_load_id FROM t_etl_load l WHERE l.source_system = 'POS' AND l.file_name = 'test_ok.csv';
    etl_run_pkg.start_run('EXTRACT_FILE', v_load_id);
END;
/
-- Oczekiwane: 13 wierszy, source_system POS;
--   P1008 quantity NULL (tekst 'abc'), P1009 sale_date NULL (data 2026-13-45),
--   P1010 unit_price NULL (przecinek dziesiętny '12,50' NIE może dać 1250), P1003 customer_name 'Piotr Wiśniewski' (długość 16) i email bez spacji na końcu: LRTRIM obcina spacje także w cudzysłowie; znaki diakrytyczne bez zniekształceń
SELECT s.src_sale_id, s.sale_date, s.customer_name, s.customer_email, s.product_code, s.quantity, s.unit_price, s.source_system
FROM stg_sales_raw s JOIN t_etl_load l ON l.load_id = s.load_id AND l.file_name = 'test_ok.csv' ORDER BY s.src_sale_id NULLS FIRST;
-- Oczekiwane: 0 wierszy (żadna cena nie może być 1250)
SELECT s.src_sale_id, s.unit_price FROM stg_sales_raw s JOIN t_etl_load l ON l.load_id = s.load_id AND l.file_name = 'test_ok.csv' WHERE s.unit_price > 1000;
-- Oczekiwane: kopia robocza usunięta (fexists = FALSE)
DECLARE
    v_exists BOOLEAN;
    v_size   NUMBER;
    v_block  PLS_INTEGER;
BEGIN
    utl_file.fgetattr('D_ETL_WORK', 'sales_pos.csv', v_exists, v_size, v_block);
    dbms_output.put_line(CASE WHEN v_exists THEN 'KOPIA ROBOCZA ISTNIEJE' ELSE 'kopia robocza usunięta' END);
END;
/

-- FL-07 Ponowne wczytanie z force: oczekiwane SUCCESS, nadal 13 wierszy w stagingu (bez duplikatów)
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    SELECT l.load_id INTO v_load_id FROM t_etl_load l WHERE l.source_system = 'POS' AND l.file_name = 'test_ok.csv';
    etl_run_pkg.start_run('EXTRACT_FILE', v_load_id, p_force => 'Y');
END;
/
SELECT COUNT(*) AS rows_cnt FROM stg_sales_raw s JOIN t_etl_load l ON l.load_id = s.load_id AND l.file_name = 'test_ok.csv';

-- FL-08 Paczka niezarejestrowana: oczekiwane ORA-20035; w t_etl_run_hist run FAILED (EXTRACT_FILE, load_id 99999)
BEGIN
    etl_run_pkg.start_run('EXTRACT_FILE', 99999);
END;
/

-- FL-09 Cały przepływ E -> T -> L: oczekiwane SUCCESS ETL_SALES;
--   fact_sales: 5 wierszy (P1001-P1005), SUM(amount) = 172.45
--   stg_sales_rejected: 8 wierszy: P1006 MISSING_CUSTOMER_EMAIL, P1007 INVALID_QUANTITY, P1008 INVALID_QUANTITY,
--     P1009 MISSING_SALE_DATE, P1010 INVALID_UNIT_PRICE, P1011 x2 DUPLICATE_IN_LOAD, wiersz bez id MISSING_SRC_SALE_ID
--   dim_customer: 4 nowych (@example.com), dim_product: 3 nowe (SKU-100/200/300),
--   dim_date: 20260302 Monday N, 20260303 Tuesday N, 20260304 Wednesday N
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    SELECT l.load_id INTO v_load_id FROM t_etl_load l WHERE l.source_system = 'POS' AND l.file_name = 'test_ok.csv';
    etl_run_pkg.start_run('ETL_SALES', v_load_id);
END;
/
SELECT COUNT(*) AS fact_cnt, SUM(f.amount) AS fact_sum FROM fact_sales f JOIN t_etl_load l ON l.load_id = f.load_id AND l.file_name = 'test_ok.csv';
SELECT r.src_sale_id, r.reject_reason FROM stg_sales_rejected r JOIN t_etl_load l ON l.load_id = r.load_id AND l.file_name = 'test_ok.csv' ORDER BY r.src_sale_id NULLS FIRST;

-- FL-10 Plik bez wierszy danych (tylko nagłówek): oczekiwane ORA-20036, run FAILED, brak wierszy w stagingu dla tej paczki
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'test_empty.csv');
    etl_run_pkg.start_run('EXTRACT_FILE', v_load_id);
END;
/

-- FL-11 Rekord o błędnej strukturze (identyfikator dłuższy niż pole): oczekiwany błąd zapytania do tabeli zewnętrznej
--   (ORA-29913 / ORA-30653 - dokładny kod do potwierdzenia przy wykonaniu), run FAILED, brak wierszy w stagingu dla paczki
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'test_bad_structure.csv');
    etl_run_pkg.start_run('EXTRACT_FILE', v_load_id);
END;
/

-- FL-12 Po błędzie kolejny plik wczytuje się poprawnie (stara kopia robocza z FL-11 zostaje zastąpiona):
--   oczekiwane SUCCESS i 13 wierszy w stagingu dla test_ok_b.csv
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'test_ok_b.csv');
    etl_run_pkg.start_run('EXTRACT_FILE', v_load_id);
END;
/
SELECT COUNT(*) AS rows_cnt FROM stg_sales_raw s JOIN t_etl_load l ON l.load_id = s.load_id AND l.file_name = 'test_ok_b.csv';

-- Podsumowanie historii: EXTRACT_FILE SUCCESS (test_ok.csv x2), FAILED (99999, test_empty, test_bad_structure), SUCCESS (test_ok_b); ETL_SALES SUCCESS
SELECT rh.run_id, rh.process_name, rh.load_id, rh.status, substr(rh.error_message, 1, 120) AS error_message
FROM t_etl_run_hist rh WHERE rh.process_name = 'EXTRACT_FILE' OR rh.load_id IN (SELECT l.load_id FROM t_etl_load l WHERE l.file_name LIKE 'test\_%.csv' ESCAPE '\') ORDER BY rh.run_id;
