-- =============================================================================
-- install.sql
-- Instaluje wszystkie obiekty projektu ETL / Star Schema
-- w PUSTYM schemacie ETL_USER, w kolejności zależności.
--
-- Uruchamia ETL_USER z SQLcl / SQL*Plus:
--   @database/deployment/install.sql
--
-- Wymagania wstępne (raz, przez DBA, nie przez ten skrypt):
--   database/admin/create_directory_d_etl_log.sql
--   database/admin/create_directories_etl_files.sql
--
-- UWAGA: tylko dla pustego schematu. W istniejącym schemacie CREATE TABLE
--        kończy się błędem ORA-00955. Zmiany istniejących obiektów
--        należą do database/migrations/.
--
-- Pliki obiektów odpowiadają stanowi po migracjach V001-V007,
-- więc świeża instalacja NIE uruchamia migracji.
-- =============================================================================

SET ECHO OFF
SET FEEDBACK ON
SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

PROMPT === Kontrola środowiska ===
SELECT USER AS db_user,
       SYS_CONTEXT('USERENV', 'CON_NAME') AS con_name
FROM   dual;

PROMPT === 1/5 Tabele frameworka ETL ===
@@../etl/tables/t_params.sql
@@../etl/tables/t_log_file.sql
@@../etl/tables/t_etl_source.sql
@@../etl/tables/t_etl_load.sql
@@../etl/tables/t_etl_process.sql
@@../etl/tables/t_etl_run_hist.sql

PROMPT === 2/5 Dane startowe frameworka ETL ===
@@../etl/seed/t_params.sql
@@../etl/seed/t_etl_process.sql
@@../etl/seed/t_etl_source.sql

PROMPT === 3/5 Tabele stagingu ===
@@../staging/tables/stg_sales_raw.sql
@@../staging/tables/stg_sales_rejected.sql
@@../staging/tables/ext_sales_pos_csv.sql

PROMPT === 4/5 Tabele hurtowni (wymiary przed faktem) ===
@@../warehouse/tables/dim_customer.sql
@@../warehouse/tables/dim_product.sql
@@../warehouse/tables/dim_date.sql
@@../warehouse/tables/fact_sales.sql

PROMPT === Widoki stagingu (zależą od tabel stagingu i hurtowni) ===
@@../staging/views/v_stg_sales_checked.sql

PROMPT === 5/5 Pakiety (w kolejności zależności) ===
-- etl_logger_pkg zależy od etl_util_pkg, t_params i t_log_file
-- etl_sales_pkg zależy od v_stg_sales_checked, tabel hurtowni i etl_logger_pkg
-- etl_file_loader_pkg zależy od t_etl_source, t_etl_load, ext_sales_pos_csv, stg_sales_raw i etl_logger_pkg
-- etl_run_pkg zależy od etl_sales_pkg i etl_file_loader_pkg (wywołania statyczne), etl_logger_pkg i tabel t_etl_*
@@../etl/packages/etl_util_pkg.sql
@@../etl/packages/etl_logger_pkg.sql
@@../etl/packages/etl_sales_pkg.sql
@@../etl/packages/etl_file_loader_pkg.sql
@@../etl/packages/etl_run_pkg.sql

PROMPT === Dostęp READ dla ETL_READONLY (jak w V001, V005, V006, V007) ===
GRANT READ ON t_params            TO etl_readonly;
GRANT READ ON t_log_file          TO etl_readonly;
GRANT READ ON t_etl_process       TO etl_readonly;
GRANT READ ON t_etl_run_hist      TO etl_readonly;
GRANT READ ON t_etl_source        TO etl_readonly;
GRANT READ ON t_etl_load          TO etl_readonly;
GRANT READ ON stg_sales_raw       TO etl_readonly;
GRANT READ ON stg_sales_rejected  TO etl_readonly;
GRANT READ ON dim_customer        TO etl_readonly;
GRANT READ ON dim_product         TO etl_readonly;
GRANT READ ON dim_date            TO etl_readonly;
GRANT READ ON fact_sales          TO etl_readonly;
GRANT READ ON v_stg_sales_checked TO etl_readonly;

WHENEVER SQLERROR CONTINUE

PROMPT === Kontrola po instalacji: obiekty INVALID (oczekiwane: brak wierszy) ===
SELECT object_name, object_type, status
FROM   user_objects
WHERE  status <> 'VALID'
ORDER  BY object_type, object_name;

PROMPT === Kontrola po instalacji: błędy kompilacji (oczekiwane: brak wierszy) ===
SELECT name, type, line, position, text
FROM   user_errors
ORDER  BY name, type, sequence;
