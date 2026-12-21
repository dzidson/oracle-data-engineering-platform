CREATE OR REPLACE PACKAGE etl_run_pkg AS
    -- Historia zmian:
    -- PS 2026-12-19 Utworzenie pakietu: start_run z kontrolą statusu paczki, p_force i historią w t_etl_run_hist.
    -- PS 2026-12-20 Dodany proces EXTRACT_FILE (wczytanie pliku CSV przez etl_file_loader_pkg).
    -- PS 2026-12-19 Komunikaty błędów i logów po polsku.

    -- Jedyny punkt wejścia procesów ETL: sprawdza status paczki, uruchamia proces, zapisuje historię.
    -- Zarządza transakcją (COMMIT / ROLLBACK), więc nie wywołuj go w trakcie własnej transakcji.
    -- Błędy: -20010 brak procesu, -20011 proces nieaktywny, -20012 paczka w toku,
    --        -20013 brak implementacji procesu, -20014 niepoprawny parametr.
    PROCEDURE start_run (
        p_process_name IN t_etl_process.process_name%TYPE,
        p_load_id      IN t_etl_run_hist.load_id%TYPE,
        p_force        IN VARCHAR2 DEFAULT 'N'
    );

END etl_run_pkg;
/

CREATE OR REPLACE PACKAGE BODY etl_run_pkg AS

    c_procedure_name CONSTANT VARCHAR2(30) := 'START_RUN';

    PROCEDURE check_process (
        p_process_name IN t_etl_process.process_name%TYPE
    ) IS
        v_is_active t_etl_process.is_active%TYPE;
    BEGIN
        SELECT
            tp.is_active
        INTO v_is_active
        FROM
            t_etl_process tp
        WHERE
            tp.process_name = p_process_name;

        IF v_is_active = 'N' THEN
            raise_application_error(-20011, 'Proces jest nieaktywny: ' || p_process_name);
        END IF;
    EXCEPTION
        WHEN no_data_found THEN
            raise_application_error(-20010, 'Nie znaleziono procesu: ' || p_process_name);
    END check_process;

    FUNCTION get_last_status (
        p_process_name IN t_etl_run_hist.process_name%TYPE,
        p_load_id      IN t_etl_run_hist.load_id%TYPE
    ) RETURN t_etl_run_hist.status%TYPE IS
        v_status t_etl_run_hist.status%TYPE;
    BEGIN
        -- agregat zawsze zwraca wiersz (NULL przy braku historii), więc bez NO_DATA_FOUND
        SELECT
            MAX(rh.status) KEEP(DENSE_RANK LAST ORDER BY rh.run_id)
        INTO v_status
        FROM
            t_etl_run_hist rh
        WHERE
                rh.process_name = p_process_name
            AND rh.load_id = p_load_id;

        RETURN v_status;
    END get_last_status;

    FUNCTION insert_running (
        p_process_name IN t_etl_run_hist.process_name%TYPE,
        p_load_id      IN t_etl_run_hist.load_id%TYPE
    ) RETURN t_etl_run_hist.run_id%TYPE IS
        -- autonomicznie: status RUNNING ma być widoczny dla innych sesji od razu
        PRAGMA autonomous_transaction;
        v_run_id t_etl_run_hist.run_id%TYPE;
    BEGIN
        INSERT INTO t_etl_run_hist (
            process_name,
            load_id,
            status,
            start_ts
        ) VALUES ( p_process_name,
                   p_load_id,
                   'RUNNING',
                   sysdate ) RETURNING run_id INTO v_run_id;

        COMMIT;
        RETURN v_run_id;
    EXCEPTION
        -- uk_t_etl_run_hist_running: inna sesja wystartowała tę paczkę w międzyczasie
        WHEN dup_val_on_index THEN
            ROLLBACK;
            raise_application_error(-20012, 'Paczka jest już w trakcie przetwarzania: '
                                            || p_process_name
                                            || ', load_id='
                                            || p_load_id);
    END insert_running;

    PROCEDURE mark_failed (
        p_run_id        IN t_etl_run_hist.run_id%TYPE,
        p_error_message IN t_etl_run_hist.error_message%TYPE
    ) IS
        -- autonomicznie: status FAILED musi przetrwać ROLLBACK danych procesu
        PRAGMA autonomous_transaction;
    BEGIN
        UPDATE t_etl_run_hist rh
        SET
            rh.status = 'FAILED',
            rh.end_ts = sysdate,
            rh.error_message = p_error_message
        WHERE
            rh.run_id = p_run_id;

        COMMIT;
    END mark_failed;

    PROCEDURE run_process (
        p_process_name IN t_etl_process.process_name%TYPE,
        p_load_id      IN t_etl_run_hist.load_id%TYPE
    ) IS
    BEGIN
        -- statyczne wywołania zamiast dynamicznego SQL: kompilator sprawdza nazwy i parametry
        CASE p_process_name
            WHEN 'EXTRACT_FILE' THEN
                etl_file_loader_pkg.run_extract(p_load_id);
            WHEN 'ETL_SALES' THEN
                etl_sales_pkg.run_etl(p_load_id);
            ELSE
                raise_application_error(-20013, 'Brak implementacji procesu: ' || p_process_name);
        END CASE;
    END run_process;

    PROCEDURE start_run (
        p_process_name IN t_etl_process.process_name%TYPE,
        p_load_id      IN t_etl_run_hist.load_id%TYPE,
        p_force        IN VARCHAR2 DEFAULT 'N'
    ) IS
        v_last_status t_etl_run_hist.status%TYPE;
        v_run_id      t_etl_run_hist.run_id%TYPE;
        v_error       t_etl_run_hist.error_message%TYPE;
    BEGIN
        IF p_load_id IS NULL THEN
            raise_application_error(-20014, 'Niepoprawny parametr: p_load_id jest pusty');
        END IF;
        IF p_force IS NULL OR p_force NOT IN ( 'Y', 'N' ) THEN
            raise_application_error(-20014, 'Niepoprawny parametr: p_force musi mieć wartość Y lub N');
        END IF;
        check_process(p_process_name);
        v_last_status := get_last_status(p_process_name, p_load_id);
        IF v_last_status = 'RUNNING' THEN
            raise_application_error(-20012, 'Paczka jest już w trakcie przetwarzania: '
                                            || p_process_name
                                            || ', load_id='
                                            || p_load_id
                                            || '. Jeśli sesja została przerwana, ustaw ręcznie status FAILED.');
        END IF;

        IF v_last_status = 'SUCCESS' AND p_force = 'N' THEN
            etl_logger_pkg.log_warning(p_load_id, p_process_name, c_procedure_name,
                                       'Paczka została już poprawnie przetworzona - pominięto. Użyj p_force => ''Y'', aby uruchomić ponownie.');
            RETURN;
        END IF;

        v_run_id := insert_running(p_process_name, p_load_id);
        etl_logger_pkg.log_info(p_load_id, p_process_name, c_procedure_name,
                                'Start uruchomienia: run_id='
                                || v_run_id
                                || ', poprzedni status='
                                || nvl(v_last_status, 'BRAK')
                                || ', force='
                                || p_force);

        BEGIN
            run_process(p_process_name, p_load_id);
            UPDATE t_etl_run_hist rh
            SET
                rh.status = 'SUCCESS',
                rh.end_ts = sysdate
            WHERE
                rh.run_id = v_run_id;

            -- jeden COMMIT: dane procesu i status SUCCESS zatwierdzane razem
            COMMIT;
        EXCEPTION
            WHEN OTHERS THEN
                v_error := etl_util_pkg.format_error;
                -- najpierw ROLLBACK: zwalnia blokadę wiersza, inaczej mark_failed czekałby na samego siebie
                ROLLBACK;
                mark_failed(v_run_id, v_error);
                etl_logger_pkg.log_error(p_load_id, p_process_name, c_procedure_name,
                                         'Uruchomienie nieudane: run_id='
                                         || v_run_id
                                         || ' | '
                                         || v_error);
                RAISE;
        END;

        etl_logger_pkg.log_info(p_load_id, p_process_name, c_procedure_name,
                                'Koniec uruchomienia: run_id='
                                || v_run_id
                                || ', status=SUCCESS');
    END start_run;

END etl_run_pkg;
/
