# Wczytywanie plików CSV (Extract)

## Zakres

Pakiet `ETL_FILE_LOADER_PKG` obsługuje etap **E** procesu ETL dla plików CSV
dostarczonych na serwer bazy. Dostarczenie pliku (data lake, SFTP, ręczne kopiowanie)
odbywa się poza Oracle i jest tematem na później. Pakiet zaczyna pracę, gdy plik
leży w katalogu wejściowym.

Obsługiwane źródło: `POS` (sprzedaż, plik CSV). Kolejne źródła dodaje się według
sekcji „Jak dodać źródło”.

## Przepływ

```
plik CSV w katalogu wejściowym (D_ETL_IN)
   │  register_file        -> load_id + wiersz w T_ETL_LOAD
   ▼
D_ETL_WORK                  kopia robocza pod stałą nazwą źródła (sales_pos.csv)
   │  run_extract          -> tabela zewnętrzna EXT_SALES_POS_CSV -> STG_SALES_RAW
   ▼
STG_SALES_RAW               dalej: ETL_RUN_PKG.START_RUN('ETL_SALES', load_id)
```

Wywołanie:

```sql
DECLARE
    v_load_id t_etl_load.load_id%TYPE;
BEGIN
    v_load_id := etl_file_loader_pkg.register_file('POS', 'sales_pos_20261220.csv');
    etl_run_pkg.start_run('EXTRACT_FILE', v_load_id);
    etl_run_pkg.start_run('ETL_SALES', v_load_id);
END;
/
```

`EXTRACT_FILE` działa przez ten sam runner co `ETL_SALES`: ma historię w `T_ETL_RUN_HIST`,
logi i jeden COMMIT na paczkę (opis w `docs/etl_run_control.md`).

## Obiekty

| Obiekt | Rola |
|---|---|
| `T_ETL_SOURCE` | Konfiguracja źródeł: nazwa, opis, stała nazwa pliku roboczego, flaga aktywności |
| `T_ETL_LOAD` | Rejestr plików: `load_id` (numeracja od 100), źródło, nazwa i rozmiar pliku, data rejestracji. Unikalne `(source_system, file_name)` |
| `EXT_SALES_POS_CSV` | Tabela zewnętrzna na kopię roboczą pliku POS, wszystkie kolumny jako tekst |
| Parametry `FILE_IN_DIRECTORY`, `FILE_WORK_DIRECTORY` | Nazwy obiektów DIRECTORY (`T_PARAMS`) |
| Proces `EXTRACT_FILE` | Wpis w `T_ETL_PROCESS`, wywołanie w `ETL_RUN_PKG.RUN_PROCESS` |

Status ładowania pliku nie jest zapisany w `T_ETL_LOAD`, bo jest w `T_ETL_RUN_HIST`.
Liczby wierszy liczymy zapytaniem po `load_id`.

## Katalogi

Foldery tworzy się na dysku serwera bazy, a obiekty DIRECTORY tworzy DBA
(`database/admin/create_directories_etl_files.sql`):

| DIRECTORY | Folder | Zastosowanie |
|---|---|---|
| `D_ETL_IN` | `C:\etl\in` | Pliki dostarczone na serwer |
| `D_ETL_WORK` | `C:\etl\work` | Kopia robocza czytana przez tabelę zewnętrzną |

Konto usługi Oracle musi mieć prawo odczytu i zapisu w obu folderach.
Brak praw objawia się błędem `ORA-29283` (UTL_FILE) lub `ORA-29913` (tabela zewnętrzna).

Plik w `D_ETL_WORK` ma zawsze tę samą nazwę (`T_ETL_SOURCE.WORK_FILE_NAME`), bo tabela zewnętrzna
ma ją zapisaną na stałe w `LOCATION`. Dzięki kopiowaniu (`UTL_FILE.FCOPY`) nazwa pliku w inbox może być dowolna
i nie potrzeba dynamicznego SQL. Dwie wartości muszą być zgodne: `WORK_FILE_NAME` oraz `LOCATION` w definicji tabeli.
To samo dotyczy `FILE_WORK_DIRECTORY` i `DEFAULT DIRECTORY` tabeli zewnętrznej.

## Format pliku POS

- kodowanie UTF-8, pierwszy wiersz to nagłówek (jest pomijany),
- separator `,`; pola zawierające przecinek ujmujemy w cudzysłów (`"Zeszyt A5, 60 kartek"`),
- spacje na początku i końcu pola są obcinane (`LRTRIM`), także wewnątrz cudzysłowu,
- kolumny w tej kolejności: `src_sale_id, sale_date, customer_name, customer_email, product_code, product_name, quantity, unit_price, store_name`,
- data w formacie `YYYY-MM-DD` (bez godziny),
- liczby z **kropką** jako separatorem dziesiętnym, najwyżej 2 miejsca po kropce (`19.99`),
- `source_system` nie występuje w pliku: pochodzi z rejestracji (`register_file`).

Przykład: `data/sales_pos_sample.csv`.

## Konwersja wartości

Tabela zewnętrzna czyta wszystko jako tekst, a czytnik zamienia go na typy stagingu.
Wartość, której nie da się przekonwertować (np. `abc` w ilości, data `2026-13-45`), zamienia się w NULL,
a widok `V_STG_SALES_CHECKED` odrzuca taki wiersz znanym kodem (`INVALID_QUANTITY`, `MISSING_SALE_DATE` itd.).
Oryginalny tekst błędnej wartości widać wtedy tylko w pliku.

**Dlaczego regexp, a nie sam `TO_NUMBER`:** przy NLS z kropką jako separatorem dziesiętnym `TO_NUMBER('12,50')`
daje **1250** bez żadnego błędu (przecinek jest traktowany jako separator tysięcy).
Dlatego liczba jest konwertowana dopiero po sprawdzeniu wzorca `^-?[0-9]{1,10}(\.[0-9]{1,2})?$`,
z jawnym `NLS_NUMERIC_CHARACTERS` niezależnym od ustawień sesji (sesje SQLcl mają u nas polski NLS).
Cena `"12,50"` w pliku trafia więc do odrzuconych (`INVALID_UNIT_PRICE`), a nie do faktu jako 1250.

## Zachowanie przy błędach

| Sytuacja | Zachowanie |
|---|---|
| Brak pliku w inbox | `-20031`, nic nie jest rejestrowane |
| Ten sam plik drugi raz | `-20032`; poprawiony plik musi mieć nową nazwę |
| Rekord o błędnej strukturze (np. za długie pole) | `REJECT LIMIT 0`: zapytanie kończy się błędem, run FAILED, rollback. Wiersze nie znikają po cichu |
| Plik bez wierszy danych | `-20036`, run FAILED |
| Przerwany przebieg | Kopia robocza może zostać; następne uruchomienie usuwa ją przed kopiowaniem |
| Ponowne uruchomienie `EXTRACT_FILE` (`p_force => 'Y'` po SUCCESS lub po błędzie) | Wiersze stagingu tej paczki są usuwane i wczytywane od nowa, bez duplikatów |

Operacje na plikach (`FCOPY`, `FREMOVE`) nie podlegają ROLLBACK. Rejestracja pliku jest zapisywana w transakcji autonomicznej,
żeby `load_id` przetrwał błąd późniejszych kroków.

## Kody błędów

| Kod | Znaczenie |
|---|---|
| -20030 | Źródło nieznane lub nieaktywne |
| -20031 | Brak pliku w katalogu wejściowym |
| -20032 | Plik już zarejestrowany |
| -20033 | Brak czytnika dla źródła |
| -20034 | Niepoprawny parametr (w tym nazwa pliku ze ścieżką) |
| -20035 | Paczka niezarejestrowana |
| -20036 | Plik bez wierszy danych |

## Jak dodać źródło

1. Dodaj wiersz do `T_ETL_SOURCE` (z nową stałą nazwą pliku roboczego).
2. Utwórz tabelę zewnętrzną dla układu kolumn tego pliku.
3. Dopisz prywatny czytnik w `ETL_FILE_LOADER_PKG` i gałąź w statycznym `CASE` w `RUN_EXTRACT`.

## Ograniczenia

- Obsługiwany jest tylko CSV i jedno źródło (`POS`).
- Jedno źródło ma jedną kopię roboczą, więc dwa równoległe ładowania tego samego źródła kolidują.
  Kolejność zapewnia orkiestrator.
- Pakiet nie wyszukuje plików w katalogu (Oracle nie ma wbudowanego listowania katalogów):
  nazwę pliku podaje wywołujący.
- Archiwizacja plików po załadowaniu nie jest jeszcze zaimplementowana.

## Wdrożenie

1. Utwórz foldery `C:\etl\in` i `C:\etl\work`, a DBA wykonuje `database/admin/create_directories_etl_files.sql`.
2. `database/migrations/V007__file_loader.sql` (tabela zewnętrzna jest tworzona pierwsza, więc brak katalogu przerwie migrację przed zmianami).
3. Kompilacja `etl_file_loader_pkg.sql`, a potem `etl_run_pkg.sql`.
4. Testy: `tests/database/etl/etl_file_loader_pkg.extract_csv.sql`.

## Wyniki testów

Testy FL-01 do FL-12 wykonano na bazie Oracle 18.4 XE (XEPDB1); szczegóły w komentarzach pliku testowego.
Kopia robocza powstaje przez `UTL_FILE.FCOPY` w trybie tekstowym, więc na serwerze Windows ma końce linii CRLF
(rozmiar kopii jest większy o liczbę linii). Dlatego w tabeli zewnętrznej wystarcza `RECORDS DELIMITED BY NEWLINE`.
Klauzula `DETECTED NEWLINE` jest w tej bazie niedostępna (błąd KUP-01008).
