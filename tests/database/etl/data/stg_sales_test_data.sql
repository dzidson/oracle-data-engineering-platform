-- Syntetyczne paczki testowe ETL_SALES: 9001 (reguły walidacji, SCD1, daty) i 9002 (duplikat z innej paczki).
-- source_system = 'TEST', klucze @test.com / P-T*, więc sprzątanie nie dotyka innych danych.
-- Usunięcie: tests/database/etl/data/stg_sales_test_cleanup.sql

INSERT INTO stg_sales_raw (src_sale_id, sale_date, customer_name, customer_email, product_code, product_name, quantity, unit_price, store_name, load_id, source_system)
SELECT 'T001', TO_DATE('2026-02-07 14:30', 'YYYY-MM-DD HH24:MI'), 'Alice Test',         'alice@test.com',  'P-T1', 'Test Product 1', 2, 10.50, 'Store A', 9001, 'TEST' FROM dual UNION ALL
-- ten sam klient, późniejsza data i nowa nazwa -> SCD1 bierze tę nazwę
SELECT 'T002', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'Alice Test-Updated', 'alice@test.com',  'P-T2', 'Test Product 2', 1, 99.99, 'Store A', 9001, 'TEST' FROM dual UNION ALL
-- e-mail ze spacjami i wielkimi literami -> customer_id = bob@test.com
SELECT 'T003', TO_DATE('2026-02-08', 'YYYY-MM-DD'),       '  Bob Test  ',       '  Bob@Test.COM ', 'P-T1', 'Test Product 1', 3, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T004', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'No Email',           NULL,              'P-T1', 'Test Product 1', 1, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T005', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'Zero Qty',           'zero@test.com',   'P-T1', 'Test Product 1', 0, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T006', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'No Price',           'noprice@test.com','P-T1', 'Test Product 1', 1, NULL,  NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T007', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'Dup One',            'dup@test.com',    'P-T1', 'Test Product 1', 1, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T007', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'Dup Two',            'dup@test.com',    'P-T1', 'Test Product 1', 1, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT NULL,   TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'No Id',              'noid@test.com',   'P-T1', 'Test Product 1', 1, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T008', NULL,                                      'No Date',            'nodate@test.com', 'P-T1', 'Test Product 1', 1, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
SELECT 'T009', TO_DATE('2026-02-09', 'YYYY-MM-DD'),       'Bad Email',          'bad-email',       'P-T1', 'Test Product 1', 1, 10.50, NULL,      9001, 'TEST' FROM dual UNION ALL
-- paczka 9002: T001 już załadowany z 9001 -> DUPLICATE_IN_FACT; T010 poprawny
SELECT 'T001', TO_DATE('2026-02-07', 'YYYY-MM-DD'),       'Alice Test',         'alice@test.com',  'P-T1', 'Test Product 1', 2, 10.50, NULL,      9002, 'TEST' FROM dual UNION ALL
SELECT 'T010', TO_DATE('2026-02-10', 'YYYY-MM-DD'),       'Carol Test',         'carol@test.com',  'P-T2', 'Test Product 2', 1, 99.99, NULL,      9002, 'TEST' FROM dual;

COMMIT;
