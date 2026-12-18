-- Test tylko do odczytu: istniejący parametr i brakujący parametr
SET SERVEROUTPUT ON
DECLARE
    v_value t_params.param_value%TYPE;
BEGIN
    v_value := etl_util_pkg.get_param('LOG_DIRECTORY');
    dbms_output.put_line('UTIL-01 existing param: '
                         || CASE WHEN v_value IS NOT NULL THEN 'PASSED' ELSE 'FAILED' END);

    BEGIN
        v_value := etl_util_pkg.get_param('NOT_EXISTING_PARAM');
        dbms_output.put_line('UTIL-02 missing param: FAILED (no exception)');
    EXCEPTION
        WHEN etl_util_pkg.e_param_not_found THEN
            dbms_output.put_line('UTIL-02 missing param: PASSED (' || sqlerrm || ')');
    END;
END;
/
