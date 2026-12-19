-- Jedno miejsce reguł walidacji i czyszczenia stagingu sprzedaży (docs/mapping.md, sekcja 4).
-- reject_reason IS NULL = wiersz poprawny; kolumny *_raw to oryginał do kopii w stg_sales_rejected.
CREATE OR REPLACE VIEW v_stg_sales_checked AS
WITH cleaned AS (
    SELECT
        s.load_id,
        s.load_dts,
        s.source_system                AS source_system_raw,
        s.src_sale_id                  AS src_sale_id_raw,
        s.sale_date                    AS sale_date_raw,
        s.customer_name                AS customer_name_raw,
        s.customer_email               AS customer_email_raw,
        s.product_code                 AS product_code_raw,
        s.product_name                 AS product_name_raw,
        s.store_name                   AS store_name_raw,
        s.quantity,
        s.unit_price,
        TRIM(s.source_system)          AS source_system,
        TRIM(s.src_sale_id)            AS src_sale_id,
        trunc(s.sale_date)             AS sale_date,
        TRIM(s.customer_name)          AS customer_name,
        lower(TRIM(s.customer_email))  AS customer_id,
        TRIM(s.product_code)           AS product_id,
        TRIM(s.product_name)           AS product_name
    FROM
        stg_sales_raw s
), flagged AS (
    SELECT
        c.*,
        COUNT(*) OVER(PARTITION BY c.load_id, c.source_system, c.src_sale_id) AS dup_in_load_cnt,
        -- ten sam klucz z innej paczki jest duplikatem; z tej samej paczki to ponowne uruchomienie
        CASE
            WHEN EXISTS (
                SELECT
                    1
                FROM
                    fact_sales f
                WHERE
                        f.source_system = c.source_system
                    AND f.src_sale_id = c.src_sale_id
                    AND f.load_id <> c.load_id
            ) THEN 'Y'
            ELSE 'N'
        END                                                                    AS dup_in_fact_flag
    FROM
        cleaned c
)
SELECT
    f.load_id,
    f.load_dts,
    f.source_system_raw,
    f.src_sale_id_raw,
    f.sale_date_raw,
    f.customer_name_raw,
    f.customer_email_raw,
    f.product_code_raw,
    f.product_name_raw,
    f.store_name_raw,
    f.quantity,
    f.unit_price,
    f.source_system,
    f.src_sale_id,
    f.sale_date,
    f.customer_name,
    f.customer_id,
    f.product_id,
    f.product_name,
    -- pierwsza niespełniona reguła wg kolejności
    CASE
        WHEN f.src_sale_id IS NULL                       THEN 'MISSING_SRC_SALE_ID'
        WHEN f.source_system IS NULL                     THEN 'MISSING_SOURCE_SYSTEM'
        WHEN f.sale_date IS NULL                         THEN 'MISSING_SALE_DATE'
        WHEN f.customer_id IS NULL                       THEN 'MISSING_CUSTOMER_EMAIL'
        WHEN instr(f.customer_id, '@') = 0               THEN 'INVALID_CUSTOMER_EMAIL'
        WHEN f.product_id IS NULL                        THEN 'MISSING_PRODUCT_CODE'
        WHEN f.quantity IS NULL OR f.quantity <= 0       THEN 'INVALID_QUANTITY'
        WHEN f.unit_price IS NULL OR f.unit_price <= 0   THEN 'INVALID_UNIT_PRICE'
        WHEN f.dup_in_load_cnt > 1                       THEN 'DUPLICATE_IN_LOAD'
        WHEN f.dup_in_fact_flag = 'Y'                    THEN 'DUPLICATE_IN_FACT'
    END AS reject_reason
FROM
    flagged f;
