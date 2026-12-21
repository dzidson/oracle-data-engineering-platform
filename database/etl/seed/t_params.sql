BEGIN
    INSERT INTO t_params (
        param_name,
        param_value,
        param_desc,
        is_active,
        created_at
    ) VALUES ( 'LOG_DIRECTORY',
               'D_ETL_LOG',
               'Oracle DIRECTORY dla logów',
               'Y',
               sysdate );

    INSERT INTO t_params (
        param_name,
        param_value,
        param_desc,
        is_active,
        created_at
    ) VALUES ( 'LOG_FILE_MASK',
               '{LOG_TYPE}_{PROCESS_NAME}_{PROCEDURE_NAME}_{DT}.log',
               'Maska pliku logów',
               'Y',
               sysdate );

    COMMIT;
EXCEPTION
    WHEN dup_val_on_index THEN
        NULL;
END;
/

-- Osobny MERGE: w bloku wyżej duplikat pierwszego parametru pominąłby kolejne
MERGE INTO t_params tp
USING (
    SELECT
        'LOG_LEVEL'                                                       AS param_name,
        'DEBUG'                                                           AS param_value,
        'Minimalny poziom logowania: DEBUG / INFO / WARNING / ERROR'      AS param_desc
    FROM
        dual
) src ON ( tp.param_name = src.param_name )
WHEN NOT MATCHED THEN
INSERT (
    param_name,
    param_value,
    param_desc,
    is_active,
    created_at )
VALUES
    ( src.param_name,
      src.param_value,
      src.param_desc,
      'Y',
      sysdate );

COMMIT;

-- Katalogi plików CSV; FILE_WORK_DIRECTORY musi odpowiadać DEFAULT DIRECTORY tabel ext_*
MERGE INTO t_params tp
USING (
    SELECT
        'FILE_IN_DIRECTORY' AS param_name,
        'D_ETL_IN' AS param_value,
        'Oracle DIRECTORY z plikami wejściowymi (inbox)' AS param_desc
    FROM
        dual
    UNION ALL
    SELECT
        'FILE_WORK_DIRECTORY',
        'D_ETL_WORK',
        'Oracle DIRECTORY z kopią roboczą pliku czytaną przez tabelę zewnętrzną'
    FROM
        dual
) src ON ( tp.param_name = src.param_name )
WHEN NOT MATCHED THEN
INSERT (
    param_name,
    param_value,
    param_desc,
    is_active,
    created_at )
VALUES
    ( src.param_name,
      src.param_value,
      src.param_desc,
      'Y',
      sysdate );

COMMIT;
