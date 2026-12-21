-- Usuwa wyłącznie dane testowe etl_file_loader_pkg: paczki zarejestrowane z plików test_*.csv oraz próbę FL-08 (load_id 99999).
-- Kolejność: fakt przed wymiarami (FK). Wiersze DIM_DATE zostają - kalendarz jest współdzielony.
-- Pliki z C:\etl\in (test_*.csv) usuń ręcznie; wpisy w t_log_file zostają.

DELETE FROM fact_sales f
WHERE
    f.load_id IN (
        SELECT
            l.load_id
        FROM
            t_etl_load l
        WHERE
            l.file_name LIKE 'test\_%.csv' ESCAPE '\'
    );

DELETE FROM dim_customer d
WHERE
    d.customer_id LIKE '%@example.com'
    AND NOT EXISTS (
        SELECT
            1
        FROM
            fact_sales f
        WHERE
            f.customer_key = d.customer_key
    );

DELETE FROM dim_product d
WHERE
    d.product_id LIKE 'SKU-%'
    AND NOT EXISTS (
        SELECT
            1
        FROM
            fact_sales f
        WHERE
            f.product_key = d.product_key
    );

DELETE FROM stg_sales_rejected r
WHERE
    r.load_id IN (
        SELECT
            l.load_id
        FROM
            t_etl_load l
        WHERE
            l.file_name LIKE 'test\_%.csv' ESCAPE '\'
    );

DELETE FROM stg_sales_raw s
WHERE
    s.load_id IN (
        SELECT
            l.load_id
        FROM
            t_etl_load l
        WHERE
            l.file_name LIKE 'test\_%.csv' ESCAPE '\'
    );

DELETE FROM t_etl_run_hist rh
WHERE
    rh.load_id IN (
        SELECT
            l.load_id
        FROM
            t_etl_load l
        WHERE
            l.file_name LIKE 'test\_%.csv' ESCAPE '\'
    )
    OR ( rh.process_name = 'EXTRACT_FILE'
         AND rh.load_id = 99999 );

DELETE FROM t_etl_load l
WHERE
    l.file_name LIKE 'test\_%.csv' ESCAPE '\';

COMMIT;
