-- Test tylko do odczytu: tekst zawiera kod ORA-01476 i backtrace
SET SERVEROUTPUT ON
DECLARE
    v_n   NUMBER;
    v_err VARCHAR2(4000);
BEGIN
    v_n := 1 / 0;
EXCEPTION
    WHEN zero_divide THEN
        v_err := etl_util_pkg.format_error;
        dbms_output.put_line('UTIL-03 format_error: '
                             || CASE WHEN v_err LIKE '%ORA-01476%' AND v_err LIKE '%BACKTRACE: ORA-06512%'
                                     THEN 'PASSED' ELSE 'FAILED' END);
        dbms_output.put_line(v_err);
END;
/
