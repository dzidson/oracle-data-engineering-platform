-- =============================================================================
-- install.sql
-- Installs all database objects of the ETL / Star Schema project
-- into an EMPTY ETL_USER schema, in dependency order.
--
-- Run as ETL_USER from SQLcl / SQL*Plus:
--   @database/deployment/install.sql
--
-- Prerequisites (run once by a DBA, not by this script):
--   database/admin/create_directory_d_etl_log.sql
--
-- NOTE: Intended for a fresh schema. On an existing schema CREATE TABLE
--       statements fail with ORA-00955. Changes to existing objects
--       belong in database/migrations/.
--
-- Object files reflect the state after migrations V001-V006,
-- so a fresh install does NOT run any migration.
-- =============================================================================

SET ECHO OFF
SET FEEDBACK ON
SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

PROMPT === Environment check ===
SELECT USER AS db_user,
       SYS_CONTEXT('USERENV', 'CON_NAME') AS con_name
FROM   dual;

PROMPT === 1/5 ETL framework tables ===
@@../etl/tables/t_params.sql
@@../etl/tables/t_log_file.sql
@@../etl/tables/t_etl_process.sql
@@../etl/tables/t_etl_run_hist.sql

PROMPT === 2/5 ETL framework seed data ===
@@../etl/seed/t_params.sql
@@../etl/seed/t_etl_process.sql

PROMPT === 3/5 Staging tables ===
@@../staging/tables/stg_sales_raw.sql
@@../staging/tables/stg_sales_rejected.sql

PROMPT === 4/5 Warehouse tables (dimensions before facts) ===
@@../warehouse/tables/dim_customer.sql
@@../warehouse/tables/dim_product.sql
@@../warehouse/tables/dim_date.sql
@@../warehouse/tables/fact_sales.sql

PROMPT === Staging views (depend on staging and warehouse tables) ===
@@../staging/views/v_stg_sales_checked.sql

PROMPT === 5/5 Packages (dependency order) ===
-- etl_logger_pkg depends on etl_util_pkg, t_params and t_log_file
-- etl_sales_pkg depends on v_stg_sales_checked, warehouse tables and etl_logger_pkg
-- etl_run_pkg depends on etl_sales_pkg (static call), etl_logger_pkg and t_etl_* tables
@@../etl/packages/etl_util_pkg.sql
@@../etl/packages/etl_logger_pkg.sql
@@../etl/packages/etl_sales_pkg.sql
@@../etl/packages/etl_run_pkg.sql

PROMPT === Read access for ETL_READONLY (same as V001, V005, V006) ===
GRANT READ ON t_params            TO etl_readonly;
GRANT READ ON t_log_file          TO etl_readonly;
GRANT READ ON t_etl_process       TO etl_readonly;
GRANT READ ON t_etl_run_hist      TO etl_readonly;
GRANT READ ON stg_sales_raw       TO etl_readonly;
GRANT READ ON stg_sales_rejected  TO etl_readonly;
GRANT READ ON dim_customer        TO etl_readonly;
GRANT READ ON dim_product         TO etl_readonly;
GRANT READ ON dim_date            TO etl_readonly;
GRANT READ ON fact_sales          TO etl_readonly;
GRANT READ ON v_stg_sales_checked TO etl_readonly;

WHENEVER SQLERROR CONTINUE

PROMPT === Post-install check: invalid objects (expected: no rows) ===
SELECT object_name, object_type, status
FROM   user_objects
WHERE  status <> 'VALID'
ORDER  BY object_type, object_name;

PROMPT === Post-install check: compilation errors (expected: no rows) ===
SELECT name, type, line, position, text
FROM   user_errors
ORDER  BY name, type, sequence;
