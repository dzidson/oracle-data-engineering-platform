-- Usuwa wyłącznie dane testowe z stg_sales_test_data.sql (paczki 9001, 9002, 9999; source_system TEST).
-- Kolejność: fakt przed wymiarami (FK). Wiersze DIM_DATE zostają - kalendarz jest współdzielony.

DELETE FROM fact_sales f
WHERE
        f.source_system = 'TEST'
    AND f.load_id IN ( 9001, 9002 );

DELETE FROM dim_customer d
WHERE
    d.customer_id LIKE '%@test.com'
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
    d.product_id LIKE 'P-T%'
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
    r.load_id IN ( 9001, 9002 );

DELETE FROM stg_sales_raw s
WHERE
        s.source_system = 'TEST'
    AND s.load_id IN ( 9001, 9002 );

DELETE FROM t_etl_run_hist rh
WHERE
        rh.process_name = 'ETL_SALES'
    AND rh.load_id IN ( 9001, 9002, 9999 );

COMMIT;
