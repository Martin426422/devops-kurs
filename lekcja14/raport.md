# Lekcja 14 - Zadanie 1

## Cel ćwiczenia
Utworzenie punktu odniesienia (baseline) dla serwera `twoja.local`.

## Przebieg testu
Wykonałem trzy serie testów przy użyciu skryptu test_server.sh.
Testy zostały przeprowadzone dla poziomów konkurencji 10, 25, 50, 100, 200 oraz 400 połączeń.

## Wyniki
Podczas wszystkich testów serwer działał poprawnie.
Nie wystąpiły żadne błędy ani odpowiedzi niepoprawne.
W zależności od poziomu konkurencji serwer osiągał od około 70 tys. do 180 tys. żądań na sekundę.

## Wnioski
Serwer poprawnie obsłużył wszystkie testy obciążeniowe.
Nie zaobserwowałem timeoutów, błędów 4xx ani 5xx. 

## nginx -v

```
nginx version: nginx/1.28.3 (Ubuntu)
```

## ab -V

```
This is ApacheBench, Version 2.3 <$Revision: 1923142 $>
Copyright 1996 Adam Twiss, Zeus Technology Ltd, http://www.zeustech.net/
Licensed to The Apache Software Foundation, http://www.apache.org/
```

## nproc

```
20
```

## free -h      

```
         total        used        free      shared  buff/cache   available
Mem:            31Gi       804Mi        30Gi       4.2Mi       546Mi        30Gi
Swap:          8.0Gi          0B       8.0Gi
```

## Sposób połączenia generatora z SUT
lokalne połączenie HTTP 'http://twoja.local/', bez udziału zewnętrznej sieci.

# Lekcja 14 - Zadanie 4

## Test 1 worker_connections 768 => 2048
Zwiększenie maksymalnej liczby jednoczesnych połączeń obsługiwanych przez procesy robocze Nginx.

### Przed zmianą
- RPS: około 100 000 - 180 000
- p95: 0 ms
- p99: 0 ms
- Błędy: 0

### Po zmianie
- RPS: około 80 000 - 120 000
- p95: 0 ms
- p99: 0 ms
- Błędy: 0

### Wniosek
Nie zaobserwowałem poprawy wydajności.
Różnice mieszczą się w naturalnym rozrzucie pomiarów dla testowanego środowiska.

## Test 2 gzip on => off
Sprawdzenie wpływu kompresji odpowiedzi HTTP na wydajność serwera.

### Przed zmianą
- RPS: około 100 000 - 180 000
- p95: 0 ms
- p99: 0 ms
- Błędy: 0

### Po zmianie
- RPS: około 76 000 - 157 000
- p95: 0 ms
- p99: 0 ms
- Błędy: 0

### Wniosek
Nie zaobserwowałem istotnej zmiany wydajności.
Testowana strona zawiera bardzo mało danych, dlatego kompresja gzip nie miała zauważalnego wpływu
na wyniki.

## Test 3 - + keepalive_timeout 15
Sprawdzenie wpływu konfiguracji Keep-Alive na wydajność serwera.

### Przed zmianą
- RPS: około 100 000 - 180 000
- p95: 0 ms
- p99: 0 ms
- Błędy: 0

### Po zmianie
- RPS: około 89 000 - 178 000
- p95: 0 ms
- p99: 0 ms
- Błędy: 0

### Wniosek
Nie zaobserwowałem istotnej zmiany wydajności. 
Dodanie parametru keepalive_timeout nie wpłynęło zauważalnie na osiągane wyniki testów.
