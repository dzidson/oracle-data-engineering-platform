MERGE INTO t_etl_process tp
USING (
    SELECT
        'ETL_SALES'                                         AS process_name,
        'Ładowanie paczki sprzedaży: staging -> model STAR' AS process_desc
    FROM
        dual
    UNION ALL
    SELECT
        'EXTRACT_FILE',
        'Wczytanie pliku CSV z katalogu wejściowego do stg_sales_raw'
    FROM
        dual
) src ON ( tp.process_name = src.process_name )
WHEN NOT MATCHED THEN
INSERT (
    process_name,
    process_desc,
    is_active,
    created_at )
VALUES
    ( src.process_name,
      src.process_desc,
      'Y',
      sysdate );

COMMIT;
