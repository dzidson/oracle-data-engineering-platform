CREATE OR REPLACE PACKAGE etl_logger_pkg AS
    -- Historia zmian:
    -- PS 2026-04-04 Utworzenie pakietu.
    -- PS 2026-12-18 Poziomy INFO i WARNING, log_exception, próg LOG_LEVEL; get_log_file_id przeniesione z etl_util_pkg.
    -- PS 2026-12-19 Komunikaty błędów i logów po polsku.

    PROCEDURE log_debug (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    );

    PROCEDURE log_info (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    );

    PROCEDURE log_warning (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    );

    PROCEDURE log_error (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    );

    -- Wywoływać w sekcji EXCEPTION; zapisuje stos błędu i backtrace jako ERROR
    PROCEDURE log_exception (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2 DEFAULT NULL
    );

END etl_logger_pkg;
/

CREATE OR REPLACE PACKAGE BODY etl_logger_pkg AS

    c_max_linesize CONSTANT PLS_INTEGER := 32767;

    FUNCTION level_rank (
        p_log_type IN VARCHAR2
    ) RETURN PLS_INTEGER IS
    BEGIN
        RETURN
            CASE p_log_type
                WHEN 'DEBUG'   THEN 1
                WHEN 'INFO'    THEN 2
                WHEN 'WARNING' THEN 3
                WHEN 'ERROR'   THEN 4
            END;
    END level_rank;

    FUNCTION is_enabled (
        p_log_type IN VARCHAR2
    ) RETURN BOOLEAN IS
        v_min_level t_params.param_value%TYPE;
    BEGIN
        v_min_level := etl_util_pkg.get_param('LOG_LEVEL');
        RETURN level_rank(p_log_type) >= nvl(level_rank(v_min_level), 1);
    EXCEPTION
        -- brak parametru nie może wyłączyć logowania; wtedy logujemy wszystko
        WHEN etl_util_pkg.e_param_not_found OR etl_util_pkg.e_param_inactive THEN
            RETURN TRUE;
    END is_enabled;

    FUNCTION get_log_file_id (
        p_file_name IN VARCHAR2
    ) RETURN NUMBER IS

        CURSOR cur_log_file IS
        SELECT
            lf.log_file_id
        FROM
            t_log_file lf
        WHERE
            lf.file_name = p_file_name;

        v_id t_log_file.log_file_id%TYPE;
    BEGIN
        -- brak pliku to normalny przypadek (pierwszy wpis dnia), więc bez wyjątku NO_DATA_FOUND
        OPEN cur_log_file;
        FETCH cur_log_file INTO v_id;
        CLOSE cur_log_file;
        RETURN v_id;
    END get_log_file_id;

    PROCEDURE write_log (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2,
        p_log_type       IN VARCHAR2
    ) IS

        PRAGMA autonomous_transaction;
        v_directory_name t_params.param_value%TYPE;
        v_file_mask      t_params.param_value%TYPE;
        v_file_name      t_log_file.file_name%TYPE;
        v_log_line       VARCHAR2(4100);
        v_dt             VARCHAR2(20);
        v_log_time       VARCHAR2(20);
        v_file_handle    utl_file.file_type;
        v_log_file_id    t_log_file.log_file_id%TYPE;
    BEGIN
        IF NOT is_enabled(p_log_type) THEN
            RETURN;
        END IF;
        v_directory_name := etl_util_pkg.get_param('LOG_DIRECTORY');
        v_file_mask := etl_util_pkg.get_param('LOG_FILE_MASK');
        v_dt := to_char(sysdate, 'YYYYMMDD');
        v_log_time := to_char(sysdate, 'HH24:MI:SS');
        v_file_name := v_file_mask;
        v_file_name := replace(v_file_name, '{LOG_TYPE}', p_log_type);
        v_file_name := replace(v_file_name, '{PROCESS_NAME}', p_process_name);
        v_file_name := replace(v_file_name, '{PROCEDURE_NAME}', p_procedure_name);
        v_file_name := replace(v_file_name, '{DT}', v_dt);
        v_log_file_id := get_log_file_id(v_file_name);
        v_log_line := '['
                      || v_log_time
                      || '] [LOAD_ID='
                      || to_char(p_load_id)
                      || '] '
                      || substr(p_message, 1, 4000);
        IF v_log_file_id IS NULL THEN
            INSERT INTO t_log_file (
                load_id,
                process_name,
                procedure_name,
                log_type,
                directory_name,
                file_name,
                status,
                message_count,
                created_at
            ) VALUES ( p_load_id,
                       p_process_name,
                       p_procedure_name,
                       p_log_type,
                       v_directory_name,
                       v_file_name,
                       'CREATED',
                       0,
                       sysdate ) RETURNING log_file_id INTO v_log_file_id;
        END IF;

        -- domyślny max_linesize (1024) obcinałby długie stosy błędów
        v_file_handle := utl_file.fopen(v_directory_name, v_file_name, 'A', c_max_linesize);
        utl_file.put_line(v_file_handle, v_log_line);
        utl_file.fclose(v_file_handle);
        UPDATE t_log_file
        SET
            status = 'WRITTEN',
            message_count = message_count + 1,
            closed_at = sysdate
        WHERE
            log_file_id = v_log_file_id;
        COMMIT;
    EXCEPTION
        -- błąd logowania nie może przerwać procesu ETL, dlatego nie propagujemy wyjątku
        WHEN OTHERS THEN
            dbms_output.put_line('ETL_LOGGER_PKG.WRITE_LOG - błąd zapisu logu: ' || etl_util_pkg.format_error);
            IF utl_file.is_open(v_file_handle) THEN
                utl_file.fclose(v_file_handle);
            END IF;
            BEGIN
                UPDATE t_log_file
                SET
                    status = 'FAILED',
                    closed_at = sysdate
                WHERE
                    log_file_id = v_log_file_id;

                COMMIT;
            EXCEPTION
                -- ROLLBACK zamyka transakcję autonomiczną, inaczej ORA-06519
                WHEN OTHERS THEN
                    ROLLBACK;
                    dbms_output.put_line('ETL_LOGGER_PKG.WRITE_LOG - błąd aktualizacji statusu: ' || etl_util_pkg.format_error);
            END;

    END write_log;

    PROCEDURE log_debug (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    ) IS
    BEGIN
        write_log(
            p_load_id        => p_load_id,
            p_process_name   => p_process_name,
            p_procedure_name => p_procedure_name,
            p_message        => p_message,
            p_log_type       => 'DEBUG'
        );
    END log_debug;

    PROCEDURE log_info (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    ) IS
    BEGIN
        write_log(
            p_load_id        => p_load_id,
            p_process_name   => p_process_name,
            p_procedure_name => p_procedure_name,
            p_message        => p_message,
            p_log_type       => 'INFO'
        );
    END log_info;

    PROCEDURE log_warning (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    ) IS
    BEGIN
        write_log(
            p_load_id        => p_load_id,
            p_process_name   => p_process_name,
            p_procedure_name => p_procedure_name,
            p_message        => p_message,
            p_log_type       => 'WARNING'
        );
    END log_warning;

    PROCEDURE log_error (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2
    ) IS
    BEGIN
        write_log(
            p_load_id        => p_load_id,
            p_process_name   => p_process_name,
            p_procedure_name => p_procedure_name,
            p_message        => p_message,
            p_log_type       => 'ERROR'
        );
    END log_error;

    PROCEDURE log_exception (
        p_load_id        IN NUMBER,
        p_process_name   IN VARCHAR2,
        p_procedure_name IN VARCHAR2,
        p_message        IN VARCHAR2 DEFAULT NULL
    ) IS
    BEGIN
        -- stos błędu pobieramy tu, zanim write_log nadpisze kontekst własnym wyjątkiem
        write_log(
            p_load_id        => p_load_id,
            p_process_name   => p_process_name,
            p_procedure_name => p_procedure_name,
            p_message        => CASE
                                    WHEN p_message IS NOT NULL THEN p_message || ' | '
                                END
                                || etl_util_pkg.format_error,
            p_log_type       => 'ERROR'
        );
    END log_exception;

END etl_logger_pkg;
/
