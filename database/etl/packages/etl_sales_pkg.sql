CREATE OR REPLACE PACKAGE etl_sales_pkg AS
    -- Historia zmian:
    -- PS 2026-01-12 Utworzenie specyfikacji pakietu.
    -- PS 2026-12-19 Body: walidacja przez v_stg_sales_checked, SCD1 wymiarów, ładowanie faktu z kontrolą -20021.
    -- PS 2026-12-19 Komunikaty błędów i logów po polsku.

    -- Główna procedura uruchamiająca ETL dla jednej paczki
    PROCEDURE run_etl (p_load_id IN NUMBER);
    -- Ładowanie wymiarów
    PROCEDURE load_dim_date (p_load_id IN NUMBER);
    PROCEDURE load_dim_customer (p_load_id IN NUMBER);
    PROCEDURE load_dim_product (p_load_id IN NUMBER);
    -- Ładowanie tabeli faktów
    PROCEDURE load_fact_sales (p_load_id IN NUMBER);
END etl_sales_pkg;
/



CREATE OR REPLACE PACKAGE BODY etl_sales_pkg AS

    -- Bez COMMIT: granice transakcji ustala etl_run_pkg.start_run
    c_process_name CONSTANT VARCHAR2(30) := 'ETL_SALES';

    PROCEDURE validate_stage (
        p_load_id IN NUMBER
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'VALIDATE_STAGE';
        v_rows_read     PLS_INTEGER;
        v_rows_rejected PLS_INTEGER;
    BEGIN
        SELECT
            COUNT(*)
        INTO v_rows_read
        FROM
            stg_sales_raw s
        WHERE
            s.load_id = p_load_id;

        IF v_rows_read = 0 THEN
            raise_application_error(-20020, 'Brak wierszy w stagingu dla load_id=' || p_load_id);
        END IF;

        -- ponowne uruchomienie paczki nie może dublować odrzutów
        DELETE FROM stg_sales_rejected r
        WHERE
            r.load_id = p_load_id;

        INSERT INTO stg_sales_rejected (
            load_id,
            source_system,
            src_sale_id,
            sale_date,
            customer_name,
            customer_email,
            product_code,
            product_name,
            quantity,
            unit_price,
            store_name,
            load_dts,
            reject_reason
        )
            SELECT
                v.load_id,
                v.source_system_raw,
                v.src_sale_id_raw,
                v.sale_date_raw,
                v.customer_name_raw,
                v.customer_email_raw,
                v.product_code_raw,
                v.product_name_raw,
                v.quantity,
                v.unit_price,
                v.store_name_raw,
                v.load_dts,
                v.reject_reason
            FROM
                v_stg_sales_checked v
            WHERE
                    v.load_id = p_load_id
                AND v.reject_reason IS NOT NULL;

        v_rows_rejected := SQL%rowcount;
        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name,
                                'Wiersze odczytane: '
                                || v_rows_read
                                || ', odrzucone: '
                                || v_rows_rejected);

        IF v_rows_rejected > 0 THEN
            etl_logger_pkg.log_warning(p_load_id, c_process_name, c_procedure_name,
                                       'Odrzucone wiersze: ' || v_rows_rejected || ' - szczegóły w stg_sales_rejected');
        END IF;

    EXCEPTION
        WHEN OTHERS THEN
            etl_logger_pkg.log_exception(p_load_id, c_process_name, c_procedure_name);
            RAISE;
    END validate_stage;

    PROCEDURE load_dim_customer (
        p_load_id IN NUMBER
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'LOAD_DIM_CUSTOMER';
    BEGIN
        -- SCD1; przy kilku wierszach klienta w paczce wygrywa najnowsza sprzedaż
        MERGE INTO dim_customer d
        USING (
            SELECT
                x.customer_id,
                x.customer_name
            FROM
                (
                    SELECT
                        v.customer_id,
                        v.customer_name,
                        ROW_NUMBER()
                        OVER(PARTITION BY v.customer_id
                             ORDER BY
                                 v.sale_date DESC, v.load_dts DESC, v.src_sale_id DESC
                        ) AS rn
                    FROM
                        v_stg_sales_checked v
                    WHERE
                            v.load_id = p_load_id
                        AND v.reject_reason IS NULL
                ) x
            WHERE
                x.rn = 1
        ) s ON ( d.customer_id = s.customer_id )
        WHEN MATCHED THEN UPDATE
        SET d.customer_name = s.customer_name,
            d.updated_at = sysdate
        -- tylko rzeczywista zmiana; brak nazwy w źródle nie kasuje istniejącej
        WHERE
                s.customer_name IS NOT NULL
            AND ( d.customer_name IS NULL
                  OR d.customer_name <> s.customer_name )
        WHEN NOT MATCHED THEN
        INSERT (
            customer_id,
            customer_name,
            segment,
            created_at )
        VALUES
            ( s.customer_id,
              s.customer_name,
              'UNKNOWN',
              sysdate );

        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Wiersze scalone (MERGE): ' || SQL%rowcount);
    EXCEPTION
        WHEN OTHERS THEN
            etl_logger_pkg.log_exception(p_load_id, c_process_name, c_procedure_name);
            RAISE;
    END load_dim_customer;

    PROCEDURE load_dim_product (
        p_load_id IN NUMBER
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'LOAD_DIM_PRODUCT';
    BEGIN
        MERGE INTO dim_product d
        USING (
            SELECT
                x.product_id,
                x.product_name
            FROM
                (
                    SELECT
                        v.product_id,
                        v.product_name,
                        ROW_NUMBER()
                        OVER(PARTITION BY v.product_id
                             ORDER BY
                                 v.sale_date DESC, v.load_dts DESC, v.src_sale_id DESC
                        ) AS rn
                    FROM
                        v_stg_sales_checked v
                    WHERE
                            v.load_id = p_load_id
                        AND v.reject_reason IS NULL
                ) x
            WHERE
                x.rn = 1
        ) s ON ( d.product_id = s.product_id )
        WHEN MATCHED THEN UPDATE
        SET d.product_name = s.product_name,
            d.updated_at = sysdate
        WHERE
                s.product_name IS NOT NULL
            AND ( d.product_name IS NULL
                  OR d.product_name <> s.product_name )
        WHEN NOT MATCHED THEN
        INSERT (
            product_id,
            product_name,
            category,
            created_at )
        VALUES
            ( s.product_id,
              s.product_name,
              'UNKNOWN',
              sysdate );

        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Wiersze scalone (MERGE): ' || SQL%rowcount);
    EXCEPTION
        WHEN OTHERS THEN
            etl_logger_pkg.log_exception(p_load_id, c_process_name, c_procedure_name);
            RAISE;
    END load_dim_product;

    PROCEDURE load_dim_date (
        p_load_id IN NUMBER
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'LOAD_DIM_DATE';
    BEGIN
        -- jawny NLS_DATE_LANGUAGE i FM: nazwy niezależne od ustawień sesji i bez dopełnienia spacjami
        MERGE INTO dim_date d
        USING (
            SELECT DISTINCT
                v.sale_date AS calendar_date
            FROM
                v_stg_sales_checked v
            WHERE
                    v.load_id = p_load_id
                AND v.reject_reason IS NULL
        ) s ON ( d.calendar_date = s.calendar_date )
        WHEN NOT MATCHED THEN
        INSERT (
            date_key,
            calendar_date,
            year,
            month,
            month_name,
            day,
            day_of_week,
            is_weekend )
        VALUES
            ( to_number(to_char(s.calendar_date, 'YYYYMMDD')),
              s.calendar_date,
              EXTRACT(YEAR FROM s.calendar_date),
              EXTRACT(MONTH FROM s.calendar_date),
              to_char(s.calendar_date, 'FMMonth', 'NLS_DATE_LANGUAGE=ENGLISH'),
              EXTRACT(DAY FROM s.calendar_date),
              to_char(s.calendar_date, 'FMDay', 'NLS_DATE_LANGUAGE=ENGLISH'),
              CASE
                  WHEN to_char(s.calendar_date, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH') IN ( 'SAT', 'SUN' ) THEN 'Y'
                  ELSE 'N'
              END );

        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Wiersze wstawione: ' || SQL%rowcount);
    EXCEPTION
        WHEN OTHERS THEN
            etl_logger_pkg.log_exception(p_load_id, c_process_name, c_procedure_name);
            RAISE;
    END load_dim_date;

    PROCEDURE load_fact_sales (
        p_load_id IN NUMBER
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'LOAD_FACT_SALES';
        v_rows_inserted PLS_INTEGER;
        v_rows_missing  PLS_INTEGER;
    BEGIN
        INSERT INTO fact_sales (
            customer_key,
            product_key,
            date_key,
            quantity,
            unit_price,
            amount,
            source_system,
            src_sale_id,
            load_id,
            load_ts
        )
            SELECT
                c.customer_key,
                p.product_key,
                dd.date_key,
                v.quantity,
                v.unit_price,
                v.quantity * v.unit_price,
                v.source_system,
                v.src_sale_id,
                v.load_id,
                sysdate
            FROM
                     v_stg_sales_checked v
                INNER JOIN dim_customer c ON c.customer_id = v.customer_id
                INNER JOIN dim_product  p ON p.product_id = v.product_id
                INNER JOIN dim_date     dd ON dd.calendar_date = v.sale_date
            WHERE
                    v.load_id = p_load_id
                AND v.reject_reason IS NULL
                -- wiersz załadowany przy poprzednim uruchomieniu tej paczki jest pomijany
                AND NOT EXISTS (
                    SELECT
                        1
                    FROM
                        fact_sales f
                    WHERE
                            f.source_system = v.source_system
                        AND f.src_sale_id = v.src_sale_id
                );

        v_rows_inserted := SQL%rowcount;

        -- INNER JOIN po cichu gubi wiersze bez wymiaru; po załadowaniu wymiarów to błąd spójności
        SELECT
            COUNT(*)
        INTO v_rows_missing
        FROM
            v_stg_sales_checked v
        WHERE
                v.load_id = p_load_id
            AND v.reject_reason IS NULL
            AND NOT EXISTS (
                SELECT
                    1
                FROM
                    fact_sales f
                WHERE
                        f.source_system = v.source_system
                    AND f.src_sale_id = v.src_sale_id
            );

        IF v_rows_missing > 0 THEN
            raise_application_error(-20021, 'Poprawne wiersze niezaładowane do fact_sales (brak dopasowania w wymiarach): ' || v_rows_missing);
        END IF;

        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Wiersze wstawione: ' || v_rows_inserted);
    EXCEPTION
        WHEN OTHERS THEN
            etl_logger_pkg.log_exception(p_load_id, c_process_name, c_procedure_name);
            RAISE;
    END load_fact_sales;

    PROCEDURE run_etl (
        p_load_id IN NUMBER
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'RUN_ETL';
    BEGIN
        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Start ETL');
        validate_stage(p_load_id);
        -- wymiary przed faktem (docs/mapping.md, sekcja 10)
        load_dim_customer(p_load_id);
        load_dim_product(p_load_id);
        load_dim_date(p_load_id);
        load_fact_sales(p_load_id);
        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Koniec ETL');
    END run_etl;

END etl_sales_pkg;
/
