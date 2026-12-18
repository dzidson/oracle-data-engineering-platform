-- Poziomy logowania INFO i WARNING oraz parametr LOG_LEVEL. Uruchamia: ETL_USER.
-- Po migracji przekompiluj etl_util_pkg i etl_logger_pkg (database/etl/packages).

WHENEVER SQLERROR EXIT SQL.SQLCODE

-- CHECK nie da się zmienić w miejscu; DROP + ADD bez wpływu na dane
alter table t_log_file drop constraint ck_t_log_file_type;
alter table t_log_file
   add constraint ck_t_log_file_type
      check ( log_type in ( 'DEBUG',
                            'INFO',
                            'WARNING',
                            'ERROR' ) );

merge into t_params tp
using (
   select 'LOG_LEVEL' as param_name,
          'DEBUG' as param_value,
          'Minimalny poziom logowania: DEBUG / INFO / WARNING / ERROR' as param_desc
     from dual
) src on ( tp.param_name = src.param_name )
when not matched then
insert (
   param_name,
   param_value,
   param_desc,
   is_active,
   created_at )
values
   ( src.param_name,
     src.param_value,
     src.param_desc,
     'Y',
     sysdate );

commit;
