# Sterowanie uruchomieniami ETL

## Obiekty

- `T_ETL_PROCESS` – rejestr procesów (`process_name`, opis, `is_active`).
- `T_ETL_RUN_HIST` – historia uruchomień: jeden wiersz = jedno uruchomienie
  procesu dla jednej paczki (`load_id`), ze statusem `RUNNING` / `SUCCESS` / `FAILED`.
- `ETL_RUN_PKG.START_RUN` – jedyny punkt wejścia procesów ETL.

## Uruchomienie

```sql
BEGIN
    etl_run_pkg.start_run(p_process_name => 'ETL_SALES', p_load_id => 5);
END;
/
```

Parametr `p_force => 'Y'` wymusza ponowne przetworzenie paczki,
która ma już status `SUCCESS`.

## Logika START_RUN

1. Proces musi istnieć w `T_ETL_PROCESS` i mieć `is_active = 'Y'`.
2. Ostatni status paczki w `T_ETL_RUN_HIST`:
   - `RUNNING` – błąd `-20012` (paczka w toku),
   - `SUCCESS` – paczka pomijana z wpisem WARNING (chyba że `p_force => 'Y'`),
   - `FAILED` lub brak historii – uruchomienie.
3. Wiersz `RUNNING` zapisywany w transakcji autonomicznej (widoczny od razu).
4. Wywołanie procedury procesu – statyczny `CASE` w `ETL_RUN_PKG.RUN_PROCESS`.
5. Sukces: status `SUCCESS` i jeden `COMMIT` dla danych i statusu.
6. Błąd: `ROLLBACK` danych, status `FAILED` z treścią błędu (transakcja autonomiczna),
   wpis ERROR w logu, ponowne zgłoszenie wyjątku.

`START_RUN` zarządza transakcją, więc nie należy go wywoływać
w trakcie innej, niezatwierdzonej transakcji.

## Dodanie nowego procesu

1. Wiersz w `T_ETL_PROCESS`.
2. Procedura procesu z sygnaturą `(p_load_id IN NUMBER)`, bez `COMMIT`.
3. Gałąź `WHEN` w `ETL_RUN_PKG.RUN_PROCESS` i rekompilacja pakietu.

## Kody błędów

| Kod | Znaczenie |
|---|---|
| -20010 | Proces nie istnieje |
| -20011 | Proces nieaktywny |
| -20012 | Paczka jest w toku (`RUNNING`) |
| -20013 | Brak implementacji procesu w `RUN_PROCESS` |
| -20014 | Niepoprawny parametr |

## Zawieszony RUNNING

Jeśli sesja zostanie przerwana w trakcie procesu, wiersz pozostaje w statusie
`RUNNING` i blokuje kolejne uruchomienia tej paczki (`-20012`).
Po upewnieniu się, że proces faktycznie nie działa, zamknij wiersz ręcznie:

```sql
UPDATE t_etl_run_hist
SET    status = 'FAILED',
       end_ts = SYSDATE,
       error_message = 'Closed manually: session terminated'
WHERE  run_id = :run_id
AND    status = 'RUNNING';

COMMIT;
```

## Liczby rekordów

Historia nie przechowuje liczników – każda tabela procesu ma `load_id`,
więc liczby są wyliczane zapytaniem (staging, odrzucone, fakt).
Procesy zapisują liczby z każdego kroku w logach (`log_info`) – dla ETL_SALES od etapu 3.
