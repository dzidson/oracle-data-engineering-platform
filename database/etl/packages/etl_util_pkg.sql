CREATE OR REPLACE PACKAGE etl_util_pkg AS
    -- Historia zmian:
    -- PS 2026-04-04 Utworzenie pakietu.
    -- PS 2026-12-18 Dodane format_error i wyjątki -20001/-20002; get_log_file_id przeniesione do etl_logger_pkg.
    -- PS 2026-12-18 get_param na SELECT INTO; backtrace w format_error bez końcowego znaku nowej linii.
    -- PS 2026-12-19 Komunikaty błędów i logów po polsku.

    -- Wyjątki publiczne, żeby wywołujący mógł je złapać po nazwie
    e_param_not_found EXCEPTION;
    e_param_inactive EXCEPTION;
    PRAGMA exception_init ( e_param_not_found, -20001 );
    PRAGMA exception_init ( e_param_inactive, -20002 );
    FUNCTION get_param (
        p_param_name IN VARCHAR2
    ) RETURN VARCHAR2;

    -- Wywoływać wyłącznie w sekcji EXCEPTION
    FUNCTION format_error RETURN VARCHAR2;

END etl_util_pkg;
/

CREATE OR REPLACE PACKAGE BODY etl_util_pkg AS

    FUNCTION get_param (
        p_param_name IN VARCHAR2
    ) RETURN VARCHAR2 IS
        v_param_value t_params.param_value%TYPE;
        v_active      t_params.is_active%TYPE;
    BEGIN
        SELECT
            tp.param_value,
            tp.is_active
        INTO
            v_param_value,
            v_active
        FROM
            t_params tp
        WHERE
            tp.param_name = p_param_name;

        IF v_active = 'N' THEN
            raise_application_error(-20002, 'Parametr jest nieaktywny: ' || p_param_name);
        END IF;
        RETURN v_param_value;
    EXCEPTION
        WHEN no_data_found THEN
            raise_application_error(-20001, 'Nie znaleziono parametru: ' || p_param_name);
    END get_param;

    FUNCTION format_error RETURN VARCHAR2 IS
    BEGIN
        -- FORMAT_ERROR_STACK zawiera już kod ORA-xxxxx i treść błędu
        RETURN substr(rtrim(dbms_utility.format_error_stack, chr(10))
                      || ' | BACKTRACE: '
                      || rtrim(dbms_utility.format_error_backtrace, chr(10)), 1, 4000);
    END format_error;

END etl_util_pkg;
/
