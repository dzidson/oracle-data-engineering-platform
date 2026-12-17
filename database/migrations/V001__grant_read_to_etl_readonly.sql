-- Dostęp tylko do odczytu dla ETL_READONLY. Uruchamia: ETL_USER.
-- READ zamiast SELECT - blokuje SELECT ... FOR UPDATE.

WHENEVER SQLERROR EXIT SQL.SQLCODE

begin
   for rec in (
      select table_name
        from user_tables
       where dropped = 'NO'
   ) loop
      execute immediate 'GRANT READ ON "'
                        || rec.table_name
                        || '" TO etl_readonly';
   end loop;
end;
/