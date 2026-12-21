CREATE OR REPLACE PACKAGE etl_file_loader_pkg AS
    -- Historia zmian:
    -- PS 2026-12-20 Utworzenie pakietu: rejestracja pliku CSV i wczytanie do stg_sales_raw (źródło POS).

    -- Cykl życia pliku: inbox -> rejestracja (load_id) -> kopia robocza -> staging.
    -- Plik musi wcześniej trafić do katalogu FILE_IN_DIRECTORY (dostarczenie jest poza Oracle).
    -- Błędy: -20030 źródło nieznane lub nieaktywne, -20031 brak pliku w katalogu wejściowym,
    --        -20032 plik już zarejestrowany, -20033 brak czytnika dla źródła,
    --        -20034 niepoprawny parametr, -20035 paczka niezarejestrowana, -20036 plik bez wierszy danych.

    -- Rejestruje plik z inbox i zwraca nowy load_id. Zapis jest autonomiczny, więc przetrwa błąd dalszych kroków.
    FUNCTION register_file (
        p_source_system IN t_etl_source.source_system%TYPE,
        p_file_name     IN t_etl_load.file_name%TYPE
    ) RETURN t_etl_load.load_id%TYPE;

    -- Wczytuje zarejestrowany plik do stg_sales_raw. Wywoływana przez etl_run_pkg.start_run('EXTRACT_FILE', load_id).
    -- Bez COMMIT: granice transakcji ustala runner.
    PROCEDURE run_extract (
        p_load_id IN t_etl_load.load_id%TYPE
    );

END etl_file_loader_pkg;
/

CREATE OR REPLACE PACKAGE BODY etl_file_loader_pkg AS

    c_process_name CONSTANT VARCHAR2(30) := 'EXTRACT_FILE';

    PROCEDURE check_source (
        p_source_system IN t_etl_source.source_system%TYPE
    ) IS
        v_is_active t_etl_source.is_active%TYPE;
    BEGIN
        SELECT
            s.is_active
        INTO v_is_active
        FROM
            t_etl_source s
        WHERE
            s.source_system = p_source_system;

        IF v_is_active = 'N' THEN
            raise_application_error(-20030, 'Źródło jest nieaktywne: ' || p_source_system);
        END IF;
    EXCEPTION
        WHEN no_data_found THEN
            raise_application_error(-20030, 'Nie znaleziono źródła: ' || p_source_system);
    END check_source;

    FUNCTION get_work_file_name (
        p_source_system IN t_etl_source.source_system%TYPE
    ) RETURN t_etl_source.work_file_name%TYPE IS
        v_work_file_name t_etl_source.work_file_name%TYPE;
    BEGIN
        SELECT
            s.work_file_name
        INTO v_work_file_name
        FROM
            t_etl_source s
        WHERE
            s.source_system = p_source_system;

        RETURN v_work_file_name;
    END get_work_file_name;

    FUNCTION insert_load (
        p_source_system IN t_etl_load.source_system%TYPE,
        p_file_name     IN t_etl_load.file_name%TYPE,
        p_file_size     IN t_etl_load.file_size%TYPE
    ) RETURN t_etl_load.load_id%TYPE IS
        -- autonomicznie: rejestracja pliku ma przetrwać ROLLBACK późniejszych kroków
        PRAGMA autonomous_transaction;
        v_load_id t_etl_load.load_id%TYPE;
    BEGIN
        INSERT INTO t_etl_load (
            source_system,
            file_name,
            file_size,
            registered_at
        ) VALUES ( p_source_system,
                   p_file_name,
                   p_file_size,
                   sysdate ) RETURNING load_id INTO v_load_id;

        COMMIT;
        RETURN v_load_id;
    EXCEPTION
        -- uk_t_etl_load_file
        WHEN dup_val_on_index THEN
            ROLLBACK;
            raise_application_error(-20032, 'Plik jest już zarejestrowany: '
                                            || p_source_system
                                            || ', '
                                            || p_file_name);
    END insert_load;

    -- Czytnik pliku POS: tekst z tabeli zewnętrznej -> typy stagingu. Konwersje jawne, bo NLS sesji bywa polski.
    PROCEDURE read_sales_pos (
        p_load_id       IN t_etl_load.load_id%TYPE,
        p_source_system IN t_etl_load.source_system%TYPE
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'READ_SALES_POS';
        v_rows PLS_INTEGER;
    BEGIN
        -- ponowne uruchomienie tej samej paczki nie może dublować wierszy stagingu
        DELETE FROM stg_sales_raw s
        WHERE
            s.load_id = p_load_id;

        -- Błędna wartość liczbowa lub data daje NULL, a widok v_stg_sales_checked odrzuci wiersz.
        -- Wzorzec regexp jest konieczny: TO_NUMBER przy NLS z kropką czyta '12,50' jako 1250.
        INSERT INTO stg_sales_raw (
            src_sale_id,
            sale_date,
            customer_name,
            customer_email,
            product_code,
            product_name,
            quantity,
            unit_price,
            store_name,
            load_id,
            source_system
        )
            SELECT
                e.src_sale_id,
                CASE
                    WHEN validate_conversion(e.sale_date AS DATE, 'YYYY-MM-DD') = 1 THEN
                        to_date(e.sale_date, 'YYYY-MM-DD')
                END,
                e.customer_name,
                e.customer_email,
                e.product_code,
                e.product_name,
                CASE
                    WHEN regexp_like(e.quantity, '^-?[0-9]{1,10}(\.[0-9]{1,2})?$') THEN
                        to_number(e.quantity, '9999999999D99', 'NLS_NUMERIC_CHARACTERS=''.,''')
                END,
                CASE
                    WHEN regexp_like(e.unit_price, '^-?[0-9]{1,10}(\.[0-9]{1,2})?$') THEN
                        to_number(e.unit_price, '9999999999D99', 'NLS_NUMERIC_CHARACTERS=''.,''')
                END,
                e.store_name,
                p_load_id,
                p_source_system
            FROM
                ext_sales_pos_csv e;

        v_rows := SQL%rowcount;
        IF v_rows = 0 THEN
            raise_application_error(-20036, 'Plik nie zawiera wierszy danych: load_id=' || p_load_id);
        END IF;
        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Wiersze wczytane do stagingu: ' || v_rows);
    END read_sales_pos;

    FUNCTION register_file (
        p_source_system IN t_etl_source.source_system%TYPE,
        p_file_name     IN t_etl_load.file_name%TYPE
    ) RETURN t_etl_load.load_id%TYPE IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'REGISTER_FILE';
        v_in_directory t_params.param_value%TYPE;
        v_exists       BOOLEAN;
        v_file_size    NUMBER;
        v_block_size   PLS_INTEGER;
        v_load_id      t_etl_load.load_id%TYPE;
    BEGIN
        -- nazwa pliku bez ścieżki: katalog wskazuje parametr, nie wywołujący
        IF p_source_system IS NULL
           OR p_file_name IS NULL
           OR instr(p_file_name, '/') > 0
           OR instr(p_file_name, '\') > 0
           OR instr(p_file_name, ':') > 0 THEN
            raise_application_error(-20034, 'Niepoprawny parametr: podaj źródło oraz nazwę pliku bez ścieżki');
        END IF;
        check_source(p_source_system);
        v_in_directory := etl_util_pkg.get_param('FILE_IN_DIRECTORY');
        utl_file.fgetattr(v_in_directory, p_file_name, v_exists, v_file_size, v_block_size);
        IF NOT v_exists THEN
            raise_application_error(-20031, 'Brak pliku w katalogu wejściowym: '
                                            || v_in_directory
                                            || ', '
                                            || p_file_name);
        END IF;

        v_load_id := insert_load(p_source_system, p_file_name, v_file_size);
        etl_logger_pkg.log_info(v_load_id, c_process_name, c_procedure_name,
                                'Zarejestrowano plik: '
                                || p_file_name
                                || ', źródło='
                                || p_source_system
                                || ', rozmiar='
                                || v_file_size
                                || ' B');
        RETURN v_load_id;
    END register_file;

    PROCEDURE run_extract (
        p_load_id IN t_etl_load.load_id%TYPE
    ) IS
        c_procedure_name CONSTANT VARCHAR2(30) := 'RUN_EXTRACT';
        v_source_system  t_etl_load.source_system%TYPE;
        v_file_name      t_etl_load.file_name%TYPE;
        v_work_file_name t_etl_source.work_file_name%TYPE;
        v_in_directory   t_params.param_value%TYPE;
        v_work_directory t_params.param_value%TYPE;
        v_exists         BOOLEAN;
        v_file_size      NUMBER;
        v_block_size     PLS_INTEGER;
    BEGIN
        IF p_load_id IS NULL THEN
            raise_application_error(-20034, 'Niepoprawny parametr: p_load_id jest pusty');
        END IF;
        BEGIN
            SELECT
                l.source_system,
                l.file_name
            INTO
                v_source_system,
                v_file_name
            FROM
                t_etl_load l
            WHERE
                l.load_id = p_load_id;

        EXCEPTION
            WHEN no_data_found THEN
                raise_application_error(-20035, 'Paczka nie jest zarejestrowana: load_id=' || p_load_id);
        END;

        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Start wczytywania pliku: ' || v_file_name);
        check_source(v_source_system);
        v_work_file_name := get_work_file_name(v_source_system);
        v_in_directory := etl_util_pkg.get_param('FILE_IN_DIRECTORY');
        v_work_directory := etl_util_pkg.get_param('FILE_WORK_DIRECTORY');

        -- kopia robocza z poprzedniego, przerwanego uruchomienia nie może podmienić danych
        utl_file.fgetattr(v_work_directory, v_work_file_name, v_exists, v_file_size, v_block_size);
        IF v_exists THEN
            utl_file.fremove(v_work_directory, v_work_file_name);
        END IF;
        utl_file.fgetattr(v_in_directory, v_file_name, v_exists, v_file_size, v_block_size);
        IF NOT v_exists THEN
            raise_application_error(-20031, 'Brak pliku w katalogu wejściowym: '
                                            || v_in_directory
                                            || ', '
                                            || v_file_name);
        END IF;

        utl_file.fcopy(v_in_directory, v_file_name, v_work_directory, v_work_file_name);

        -- statyczny wybór czytnika, tak jak w etl_run_pkg: bez dynamicznego SQL
        CASE v_source_system
            WHEN 'POS' THEN
                read_sales_pos(p_load_id, v_source_system);
            ELSE
                raise_application_error(-20033, 'Brak czytnika dla źródła: ' || v_source_system);
        END CASE;

        utl_file.fremove(v_work_directory, v_work_file_name);
        etl_logger_pkg.log_info(p_load_id, c_process_name, c_procedure_name, 'Koniec wczytywania pliku: ' || v_file_name);
    EXCEPTION
        WHEN OTHERS THEN
            etl_logger_pkg.log_exception(p_load_id, c_process_name, c_procedure_name);
            RAISE;
    END run_extract;

END etl_file_loader_pkg;
/
