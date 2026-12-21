-- Tabela zewnętrzna na plik CSV sprzedaży ze źródła POS. Wymaga DIRECTORY D_ETL_WORK (database/admin).
-- Wszystkie kolumny są tekstem: konwersję typów robi czytnik w etl_file_loader_pkg (niezależnie od NLS sesji).
-- REJECT LIMIT 0: rekord o błędnej strukturze przerywa zapytanie, zamiast zniknąć po cichu.
-- LOCATION musi odpowiadać t_etl_source.work_file_name dla źródła POS.
CREATE TABLE ext_sales_pos_csv (
    src_sale_id    VARCHAR2(50),
    sale_date      VARCHAR2(50),
    customer_name  VARCHAR2(200),
    customer_email VARCHAR2(200),
    product_code   VARCHAR2(50),
    product_name   VARCHAR2(200),
    quantity       VARCHAR2(50),
    unit_price     VARCHAR2(50),
    store_name     VARCHAR2(200)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY d_etl_work
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY NEWLINE
        CHARACTERSET AL32UTF8
        NOBADFILE NODISCARDFILE NOLOGFILE
        SKIP 1
        FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LRTRIM
        MISSING FIELD VALUES ARE NULL
        (
            src_sale_id    CHAR(50),
            sale_date      CHAR(50),
            customer_name  CHAR(200),
            customer_email CHAR(200),
            product_code   CHAR(50),
            product_name   CHAR(200),
            quantity       CHAR(50),
            unit_price     CHAR(50),
            store_name     CHAR(200)
        )
    )
    LOCATION ('sales_pos.csv')
)
REJECT LIMIT 0;
