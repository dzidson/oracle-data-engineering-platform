# Mini ETL – model STAR (Oracle + PL/SQL)

Projekt edukacyjny przedstawiający budowę mini-hurtowni danych
w modelu STAR oraz prosty proces ETL realizowany w Oracle PL/SQL.

Dane przechodzą przez warstwę stagingu, następnie zasilają tabele
wymiarów (DIM) oraz tabelę faktów (FACT).


## Zakres projektu

- model danych STAR:
  - DIM_CUSTOMER
  - DIM_PRODUCT
  - DIM_DATE
  - FACT_SALES
- warstwa STAGING dla danych surowych
- proces ETL (staging → dimensions → fact)
- logowanie przebiegu ETL oraz błędów
- przykładowe dane testowe


## Struktura repozytorium

- `database/admin` – skrypty administracyjne (DIRECTORY, uprawnienia; uruchamiane przez DBA)
- `database/etl/tables` – tabele techniczne frameworku ETL (parametry, logi)
- `database/etl/seed` – dane początkowe (parametry ETL)
- `database/etl/packages` – logika ETL (pakiety PL/SQL)
- `database/staging/tables` – tabele stagingowe (STG)
- `database/warehouse/tables` – tabele wymiarów i faktów (DIM, FACT)
- `database/deployment` – skrypt instalacyjny z kolejnością wdrażania
- `tests/database` – skrypty testowe SQL / PL/SQL
- `docs` – dokumentacja projektu i opis modelu

Każdy obiekt bazodanowy znajduje się w osobnym pliku nazwanym tak jak obiekt.


## Warstwa STAGING

Warstwa stagingu przechowuje dane surowe dokładnie w takiej postaci,
w jakiej trafiają z systemu źródłowego.

Celem stagingu jest:
- oddzielenie danych źródłowych od modelu analitycznego,
- umożliwienie walidacji i kontroli jakości danych,
- zapewnienie możliwości audytu i debugowania procesu ETL.


## Proces ETL

1. Załadowanie danych surowych do tabel stagingowych
2. Przetworzenie i deduplikacja danych wymiarów (DIM)
3. Zasilenie tabeli faktów (FACT_SALES)
4. Rejestracja statystyk i błędów procesu ETL


## Uruchomienie projektu

1. Utwórz użytkownika w Oracle (np. `etl_user`).
2. Jako DBA uruchom `database/admin/create_directory_d_etl_log.sql`
   (katalog `C:\etl\log` musi istnieć na serwerze bazy).
3. Jako `etl_user` uruchom skrypt instalacyjny:

   ```sql
   @database/deployment/install.sql
   ```

   Skrypt tworzy obiekty w kolejności zależności i na końcu
   sprawdza obiekty nieprawidłowe oraz błędy kompilacji.
4. Testy loggera znajdują się w `tests/database/etl`.

## Stan projektu

- Zaimplementowane: tabele modelu STAR i stagingu, parametry ETL,
  logowanie do plików (`etl_logger_pkg`, `etl_util_pkg`).
- W trakcie: proces ładowania hurtowni (`etl_sales_pkg` – obecnie tylko specyfikacja).

## Cele projektu

- zrozumienie modelu danych STAR
- poznanie architektury hurtowni danych
- praktyczna realizacja procesu ETL
- praca z PL/SQL (procedury, pakiety)
- kontrola jakości danych i logowanie ETL
