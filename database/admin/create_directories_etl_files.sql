-- do wykonania z uzytkownika sys w XEPDB1 (jak create_directory_d_etl_log.sql)
-- Najpierw utwórz foldery na dysku serwera bazy: C:\etl\in oraz C:\etl\work.
-- Konto usługi Oracle musi mieć do nich prawo odczytu i zapisu.
-- D_ETL_IN   - tu trafiają pliki CSV dostarczone na serwer (inbox)
-- D_ETL_WORK - kopia robocza pod stałą nazwą, którą czyta tabela zewnętrzna
CREATE OR REPLACE DIRECTORY D_ETL_IN AS 'C:\etl\in';
CREATE OR REPLACE DIRECTORY D_ETL_WORK AS 'C:\etl\work';
GRANT READ, WRITE ON DIRECTORY D_ETL_IN TO etl_user;
GRANT READ, WRITE ON DIRECTORY D_ETL_WORK TO etl_user;
