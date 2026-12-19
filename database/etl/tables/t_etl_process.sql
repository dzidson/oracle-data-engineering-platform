CREATE TABLE t_etl_process (
    process_name VARCHAR2(100) NOT NULL,
    process_desc VARCHAR2(500),
    is_active    CHAR(1) DEFAULT 'Y' NOT NULL,
    created_at   DATE DEFAULT SYSDATE NOT NULL,
    updated_at   DATE
);

ALTER TABLE t_etl_process
ADD CONSTRAINT pk_t_etl_process PRIMARY KEY (process_name);

ALTER TABLE t_etl_process
ADD CONSTRAINT ck_t_etl_process_active CHECK (is_active IN ('Y','N'));
