-- Oczekiwane: wpis ERROR ze stosem ORA-01476 i backtrace, blok kończy się bez błędu
DECLARE
    v_n NUMBER;
BEGIN
    v_n := 1 / 0;
EXCEPTION
    WHEN zero_divide THEN
        etl_logger_pkg.log_exception(
            p_load_id        => 1,
            p_process_name   => 'ETL_SALES',
            p_procedure_name => 'LOAD_DIM_DATE',
            p_message        => 'TEST_EXCEPTION'
        );
END;
/
