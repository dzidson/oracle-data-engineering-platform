MERGE INTO t_etl_source ts
USING (
    SELECT
        'POS'                                         AS source_system,
        'Sprzedaż ze sklepów POS (plik CSV)'          AS source_desc,
        'sales_pos.csv'                               AS work_file_name
    FROM
        dual
) src ON ( ts.source_system = src.source_system )
WHEN NOT MATCHED THEN
INSERT (
    source_system,
    source_desc,
    work_file_name,
    is_active,
    created_at )
VALUES
    ( src.source_system,
      src.source_desc,
      src.work_file_name,
      'Y',
      sysdate );

COMMIT;
