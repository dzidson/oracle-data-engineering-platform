-- Testy integracyjne ETL_SALES uruchamianego przez etl_run_pkg.start_run.
-- Warunek wstępny: tests/database/etl/data/stg_sales_test_data.sql; po testach: stg_sales_test_cleanup.sql.
-- Każdy blok uruchamiaj osobno; oczekiwany wynik w komentarzu nad blokiem.

-- ETL-01 Niepoprawne parametry: oczekiwane ORA-20014 (dwa razy), brak wierszy w t_etl_run_hist
BEGIN
    etl_run_pkg.start_run('ETL_SALES', NULL);
END;
/
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9001, p_force => 'X');
END;
/

-- ETL-02 Nieznany proces: oczekiwane ORA-20010
BEGIN
    etl_run_pkg.start_run('NOT_EXISTING_PROCESS', 9001);
END;
/

-- ETL-03 Proces nieaktywny: oczekiwane ORA-20011; ROLLBACK przywraca is_active = 'Y'
UPDATE t_etl_process SET is_active = 'N' WHERE process_name = 'ETL_SALES';
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9001);
END;
/
ROLLBACK;

-- ETL-04 Pusta paczka: oczekiwane ORA-20020, w t_etl_run_hist run FAILED dla load_id 9999 z treścią błędu
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9999);
END;
/

-- ETL-05 Paczka w toku: oczekiwane ORA-20012; ROLLBACK usuwa sztuczny wiersz RUNNING
INSERT INTO t_etl_run_hist (process_name, load_id, status) VALUES ('ETL_SALES', 9001, 'RUNNING');
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9001);
END;
/
ROLLBACK;

-- ETL-06 Pełne ładowanie 9001: oczekiwane SUCCESS
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9001);
END;
/
-- Oczekiwane: 3 wiersze w fakcie, SUM(amount) = 152.49
SELECT COUNT(*) AS fact_rows, SUM(f.amount) AS amount_sum FROM fact_sales f WHERE f.load_id = 9001;
-- Oczekiwane 8 odrzutów: DUPLICATE_IN_LOAD x2, INVALID_CUSTOMER_EMAIL, INVALID_QUANTITY, INVALID_UNIT_PRICE,
-- MISSING_CUSTOMER_EMAIL, MISSING_SALE_DATE, MISSING_SRC_SALE_ID
SELECT r.reject_reason, COUNT(*) AS cnt FROM stg_sales_rejected r WHERE r.load_id = 9001 GROUP BY r.reject_reason ORDER BY 1;
-- Oczekiwane: alice@test.com = 'Alice Test-Updated', bob@test.com = 'Bob Test', segment UNKNOWN
SELECT d.customer_id, d.customer_name, d.segment FROM dim_customer d WHERE d.customer_id LIKE '%@test.com' ORDER BY 1;
-- Oczekiwane: P-T1, P-T2, category UNKNOWN
SELECT d.product_id, d.product_name, d.category FROM dim_product d WHERE d.product_id LIKE 'P-T%' ORDER BY 1;
-- Oczekiwane: 20260207 Saturday Y, 20260208 Sunday Y, 20260209 Monday N, month_name 'February'
SELECT d.date_key, d.month_name, d.day_of_week, d.is_weekend FROM dim_date d
WHERE d.calendar_date BETWEEN DATE '2026-02-07' AND DATE '2026-02-10' ORDER BY 1;

-- ETL-07 Ponowne uruchomienie bez force: oczekiwane pominięcie (brak nowego wiersza w historii, WARNING w logu)
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9001);
END;
/

-- ETL-08 Ponowne uruchomienie z force: oczekiwane SUCCESS, nadal 3 wiersze w fakcie i 8 odrzutów (idempotencja)
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9001, p_force => 'Y');
END;
/
SELECT
    (SELECT COUNT(*) FROM fact_sales f WHERE f.load_id = 9001)         AS fact_rows,
    (SELECT COUNT(*) FROM stg_sales_rejected r WHERE r.load_id = 9001) AS rejected_rows
FROM dual;

-- ETL-09 Paczka 9002: oczekiwane SUCCESS, T001 odrzucony jako DUPLICATE_IN_FACT, T010 w fakcie, nowy klient carol
BEGIN
    etl_run_pkg.start_run('ETL_SALES', 9002);
END;
/
SELECT r.src_sale_id, r.reject_reason FROM stg_sales_rejected r WHERE r.load_id = 9002;
SELECT f.src_sale_id, f.amount FROM fact_sales f WHERE f.load_id = 9002;

-- Historia: oczekiwane 9999 FAILED, 9001 SUCCESS x2, 9002 SUCCESS; brak RUNNING
SELECT rh.run_id, rh.load_id, rh.status, rh.error_message FROM t_etl_run_hist rh
WHERE rh.load_id IN (9001, 9002, 9999) ORDER BY rh.run_id;
