CREATE TABLE dim_date (
    date_key        NUMBER PRIMARY KEY,   -- np. 20260106
    calendar_date   DATE NOT NULL,        -- prawdziwa data
    year            NUMBER,
    month           NUMBER,
    month_name      VARCHAR2(20),
    day             NUMBER,
    day_of_week     VARCHAR2(20),
    is_weekend      CHAR(1)               -- 'Y' lub 'N'
);

ALTER TABLE dim_date
ADD CONSTRAINT uk_dim_date_calendar_date UNIQUE (calendar_date);

ALTER TABLE dim_date
ADD CONSTRAINT ck_dim_date_weekend CHECK (is_weekend IN ('Y','N'));
