-- Wymagane wartości w tabelach frameworka ETL. Uruchamia: ETL_USER.
-- UNIQUE na file_name: duplikat pliku logu ma dać błąd, a nie cichy drugi wiersz.

WHENEVER SQLERROR EXIT SQL.SQLCODE

alter table t_params modify (
   param_name not null
);

alter table t_log_file modify (
   log_type  not null,
   file_name not null,
   status    not null
);
alter table t_log_file add constraint uk_t_log_file_name unique ( file_name );
