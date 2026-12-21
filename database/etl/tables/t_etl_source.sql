-- Konfiguracja źródeł plikowych. work_file_name musi odpowiadać LOCATION tabeli zewnętrznej danego źródła.
CREATE TABLE t_etl_source (
    source_system  VARCHAR2(50) NOT NULL,
    source_desc    VARCHAR2(500),
    work_file_name VARCHAR2(255) NOT NULL,
    is_active      CHAR(1) DEFAULT 'Y' NOT NULL,
    created_at     DATE DEFAULT SYSDATE NOT NULL
);

ALTER TABLE t_etl_source
ADD CONSTRAINT pk_t_etl_source PRIMARY KEY (source_system);

-- Dwa źródła nie mogą dzielić jednego pliku roboczego
ALTER TABLE t_etl_source
ADD CONSTRAINT uk_t_etl_source_work_file UNIQUE (work_file_name);

ALTER TABLE t_etl_source
ADD CONSTRAINT ck_t_etl_source_active CHECK (is_active IN ('Y','N'));
