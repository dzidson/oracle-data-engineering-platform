# Dokumentacja mapowania ETL – Mini hurtownia STAR

## 1. Cel dokumentu
Dokument opisuje mapowanie danych z tabeli staging `stg_sales_raw`
do modelu gwiazdy (STAR) obejmującego:
- `DIM_CUSTOMER`
- `DIM_PRODUCT`
- `DIM_DATE`
- `FACT_SALES`

Dokument stanowi podstawę implementacji procesu ETL w PL/SQL.

## 2. Źródło danych (STAGING)

Tabela: `stg_sales_raw`  
Dane sprzedażowe pochodzą z różnych systemów źródłowych
(np. POS, API, pliki płaskie w formatach CSV, XML, JSON)
i są ładowane do warstwy staging w postaci paczek
identyfikowanych przez `load_id`.

Proces ingestu zakłada, że jedna paczka (`load_id`) zawiera dane z jednego źródła.


## 3. Reguły globalne ETL

GR-01 – Przetwarzanie paczkami
ETL przetwarza dane dla jednego `load_id`.

GR-02 – Normalizacja danych 
Pola tekstowe są czyszczone (`TRIM`), puste wartości traktowane jako NULL.

GR-03 – Obsługa błędów  
Staging przyjmuje wszystkie dane surowe (brak ograniczeń na `stg_sales_raw`).
Rekordy niespełniające walidacji są kopiowane do `stg_sales_rejected`
razem z powodem odrzucenia (`reject_reason`).
Błędy pojedynczych rekordów nie przerywają całej paczki.

GR-04 – Idempotencja  
Ponowne przetworzenie tego samego `load_id` nie tworzy duplikatów:
wymiary ładowane są przez MERGE, fakt chroni `UNIQUE (source_system, src_sale_id)`.


## 4. Walidacje wejściowe (STAGING)

Reguły są zaimplementowane w jednym miejscu: widok `v_stg_sales_checked`
(kolumna `reject_reason`; NULL = wiersz poprawny). Wiersz dostaje kod
pierwszej niespełnionej reguły, w kolejności z tabeli:

| Reguła (po TRIM) | `reject_reason` |
|---|---|
| `src_sale_id` NOT NULL | `MISSING_SRC_SALE_ID` |
| `source_system` NOT NULL | `MISSING_SOURCE_SYSTEM` |
| `sale_date` NOT NULL | `MISSING_SALE_DATE` |
| `customer_email` NOT NULL | `MISSING_CUSTOMER_EMAIL` |
| `customer_email` zawiera `@` | `INVALID_CUSTOMER_EMAIL` |
| `product_code` NOT NULL | `MISSING_PRODUCT_CODE` |
| `quantity` NOT NULL i `> 0` | `INVALID_QUANTITY` |
| `unit_price` NOT NULL i `> 0` | `INVALID_UNIT_PRICE` |
| klucz `(source_system, src_sale_id)` występuje w paczce więcej niż raz | `DUPLICATE_IN_LOAD` (odrzucane wszystkie kopie) |
| klucz istnieje w `FACT_SALES` z **innej** paczki | `DUPLICATE_IN_FACT` |

Klucz istniejący w `FACT_SALES` z **tej samej** paczki to ponowne
uruchomienie – wiersz nie jest odrzucany, tylko pomijany przy ładowaniu faktu.

Pusta paczka (brak wierszy dla `load_id`) kończy proces błędem `-20020`.
`store_name` nie jest ładowany (brak wymiaru sklepu).

## 5. Mapowanie STAGING -> DIM_CUSTOMER

Tabela docelowa: `DIM_CUSTOMER`
Klucze
- Surrogate key: `customer_key` (GENERATED AS IDENTITY)
- Klucz biznesowy: `customer_id` (UNIQUE `uk_dim_customer_id`)

### Tabela mapowania

| STAGING COLUMN | DIM_CUSTOMER COLUMN | Transformacja / Reguła |
|---------------|---------------------|------------------------|
| customer_email | customer_id | LOWER(TRIM(customer_email)) |
| customer_name | customer_name | TRIM |
| (stała) | segment | 'UNKNOWN' |
| (system) | updated_at | SYSDATE przy zmianie atrybutów |

### Reguły (SCD Type 1)
- deduplikacja po `customer_id`; przy kilku wierszach klienta w paczce wygrywa najnowsza `sale_date`
- klient nie istnieje -> insert nowego rekordu
- klient istnieje i atrybuty się zmieniły -> update atrybutów i `updated_at`
  (NULL w źródle nie nadpisuje istniejącej wartości)
- klient istnieje bez zmian -> brak operacji
- SCD Type 2 planowane jako osobny etap

## 6. Mapowanie STAGING -> DIM_PRODUCT

Tabela docelowa: `DIM_PRODUCT`
Klucze
- Surrogate key: `product_key` (GENERATED AS IDENTITY)
- Klucz biznesowy: `product_id` (UNIQUE `uk_dim_product_id`)

### Tabela mapowania

| STAGING COLUMN | DIM_PRODUCT COLUMN | Transformacja / Reguła |
|---------------|--------------------|------------------------|
| product_code | product_id | TRIM |
| product_name | product_name | TRIM |
| (stała) | category | 'UNKNOWN' |
| (system) | updated_at | SYSDATE przy zmianie atrybutów |

### Reguły (SCD Type 1)
- deduplikacja po `product_id`; przy kilku wierszach produktu w paczce wygrywa najnowsza `sale_date`
- brak produktu -> insert do DIM_PRODUCT
- produkt istnieje i atrybuty się zmieniły -> update atrybutów i `updated_at`

## 7. Mapowanie STAGING -> DIM_DATE

Tabela docelowa: `DIM_DATE`

Klucz
- `date_key` w formacie YYYYMMDD

### Tabela mapowania

| STAGING COLUMN | DIM_DATE COLUMN | Transformacja / Reguła |
|---------------|-----------------|------------------------|
| sale_date | calendar_date | TRUNC(sale_date) |
| sale_date | date_key | TO_NUMBER(TO_CHAR(sale_date, 'YYYYMMDD')) |
| sale_date | year | EXTRACT(YEAR FROM sale_date) |
| sale_date | month | EXTRACT(MONTH FROM sale_date) |
| sale_date | month_name | TO_CHAR(sale_date, 'FMMonth', 'NLS_DATE_LANGUAGE=ENGLISH') |
| sale_date | day | EXTRACT(DAY FROM sale_date) |
| sale_date | day_of_week | TO_CHAR(sale_date, 'FMDay', 'NLS_DATE_LANGUAGE=ENGLISH') |
| sale_date | is_weekend | CASE WHEN TO_CHAR(sale_date,'DY','NLS_DATE_LANGUAGE=ENGLISH') IN ('SAT','SUN') THEN 'Y' ELSE 'N' END |

### Reguły
- każda unikalna data sprzedaży musi istnieć w DIM_DATE
- brak daty → rekord błędny

## 8. Mapowanie STAGING -> FACT_SALES

Tabela docelowa: `FACT_SALES`

### Ziarnistość
1 wiersz = 1 pozycja sprzedaży ze źródła, identyfikowana przez
`(source_system, src_sale_id)` (UNIQUE `uk_fact_sales_src`).

### Klucze obce
- `customer_key` -> DIM_CUSTOMER (`fk_fact_sales_customer`)
- `product_key` -> DIM_PRODUCT (`fk_fact_sales_product`)
- `date_key` -> DIM_DATE (`fk_fact_sales_date`)

### Tabela mapowania

| STAGING COLUMN | FACT_SALES COLUMN | Transformacja / Reguła |
|---------------|-------------------|------------------------|
| source_system | source_system | bez zmian |
| src_sale_id | src_sale_id | TRIM |
| load_id | load_id | bez zmian |
| quantity | quantity | bez zmian |
| unit_price | unit_price | bez zmian |
| quantity, unit_price | amount | quantity * unit_price |
| (lookup) | customer_key | lookup DIM_CUSTOMER |
| (lookup) | product_key | lookup DIM_PRODUCT |
| (lookup) | date_key | lookup DIM_DATE |

### Reguły
- FACT ładowany po wymiarach
- poprawny wiersz bez lookupu do wymiaru -> błąd spójności `-20021`, cała paczka wycofana
  (wymiary są ładowane z tych samych poprawnych wierszy, więc w normalnym przebiegu nie występuje)
- rekord już istniejący w FACT_SALES z tej samej paczki (ponowne uruchomienie) -> pomijany

## 9. Rekordy odrzucone (STG_SALES_REJECTED)

Tabela: `stg_sales_rejected`

- zawiera pełną kopię kolumn surowego wiersza ze `stg_sales_raw`
- `reject_reason` – powód odrzucenia (kody z sekcji 4)
- przy ponownym uruchomieniu paczki jej poprzednie odrzuty są usuwane i zapisywane od nowa
- `rejected_at` – czas odrzucenia
- wiersz w `stg_sales_raw` pozostaje bez zmian (staging przechowuje dane surowe)

## 10. Kolejność ładowania

1. DIM_CUSTOMER  
2. DIM_PRODUCT  
3. DIM_DATE  
4. FACT_SALES  

## 11. Podsumowanie
Proces ETL przekształca dane surowe ze stagingu
do modelu STAR, zapewniając deduplikację wymiarów,
walidację danych oraz spójność referencyjną tabeli faktów.
