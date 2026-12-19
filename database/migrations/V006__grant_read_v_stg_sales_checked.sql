-- Odczyt widoku walidacyjnego dla ETL_READONLY (weryfikacja i Data Quality). Uruchamia: ETL_USER.
-- Wymaga wcześniejszego utworzenia database/staging/views/v_stg_sales_checked.sql.

WHENEVER SQLERROR EXIT SQL.SQLCODE

grant read on v_stg_sales_checked to etl_readonly;
