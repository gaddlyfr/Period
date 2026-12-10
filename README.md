<p align="center">
  <img src="docs/logo.png" width="160" alt="Logo Period">
</p>

<h1 align="center">Period</h1>

<p align="center">
  Plan lekcji i zastępstwa z Librusa w pasku menu macOS.<br>
  macOS 14+ · Apple Silicon i Intel
</p>

> Dawniej **MacClass** (a jeszcze wcześniej **Dzwonek**). Po instalacji Period przenosi ustawienia, zapisany plan i logowanie automatycznie — macOS może raz zapytać o dostęp do starego wpisu w Pęku kluczy. Starą aplikację możesz potem usunąć.

---

## Co robi

- **Odliczanie w pasku menu:** `Matematyka · 12 min` w trakcie lekcji, `Przerwa → Fizyka za 5 min` na przerwie, `Chemia 08:00` przed lekcjami. Po lekcjach sama ikona 🔔.
- **Plan dnia i tygodnia** po kliknięciu ikony: bieżąca lekcja z paskiem postępu, wybór dnia (bieżący i następny tydzień), sale, nauczyciele, grupy.
- **Zastępstwa i zmiany** prosto z Librusa:
  - **Zastępstwo:** fioletowa plakietka, z informacją, co było zamiast i za kogo.
  - **Odwołana lekcja:** przekreślona, na czerwono. Odliczanie ją pomija.
  - **Zmiana sali:** na żółto, ze starą salą.
  - Przy dniach ze zmianami widać kropkę.
- **Powiadomienia** o nowych zastępstwach i odwołanych lekcjach, a opcjonalnie przypomnienie 1–10 min przed lekcją.
- **Terminarz:** sprawdziany, kartkówki i zadania domowe z Librusa — w osobnej zakładce, przy lekcjach w planie i w odliczaniu („Sprawdzian · Fizyka — za 2 dni”). Wieczorem przypomnienie o jutrzejszych sprawdzianach (godzinę ustawiasz).
- **Poczta:** wiadomości z Librusa (nadawca, temat, początek treści, licznik nieprzeczytanych) i ogłoszenia szkoły; powiadomienia o nowych.
- **Notatki do lekcji:** prawy przycisk na lekcji → „Dodaj notatkę…” (np. „przynieść cyrkiel”) — na jedną lekcję albo na każdą lekcję przedmiotu. Przypomnienie 10 min przed lekcją.
- **Odliczanie:** do końca lekcji dziś, do weekendu (według Twojego planu), do przerwy świątecznej, do ferii (datę ustawiasz w ustawieniach, bo zależy od województwa) i do wakacji.
- **Aktualizacje:** raz dziennie sprawdza na GitHubie, czy jest nowa wersja; nowa wersja **instaluje się sama** — pobiera się w tle, a aplikacja uruchamia się ponownie na sekundę (stara trafia do Kosza; można wyłączyć).
- **Język:** polski i angielski, wybierany automatycznie według ustawień systemu.
- **Działa offline:** ostatnio pobrany plan jest zapisany na dysku. Odświeżanie co 30 min i po wybudzeniu Maca.
- **Tryb demo** z przykładowym planem, do wypróbowania bez konta.

## Prywatność i bezpieczeństwo

- Hasło jest zapisywane wyłącznie w **Pęku kluczy macOS** i wysyłane tylko do `api.librus.pl` przy logowaniu.
- Pobrany plan leży w `~/Library/Application Support/Period/timetable.json` z prawami tylko dla Ciebie (600).
- Bez telemetrii. Aplikacja łączy się wyłącznie z serwerami Librusa i z GitHubem (raz dziennie sprawdza, czy jest nowa wersja — można wyłączyć).
- „Wyloguj” w ustawieniach usuwa hasło, sesję i zapisany plan.

> ⚠️ Period **nie jest powiązany z Librusem**. Korzysta z nieoficjalnego API Librus Synergia (to samo logowanie co w przeglądarce). Jeśli Librus zmieni sposób logowania, aplikacja może chwilowo przestać pobierać plan. Ostatnio pobrany plan zostaje wtedy dostępny.

## Instalacja

### Sposób 1: skrypt instalacyjny (zalecany)

Wymaga **Xcode** (z App Store) i [Homebrew](https://brew.sh) (skrypt sam doinstaluje XcodeGen).

```bash
git clone https://github.com/gaddlyfr/Period.git
cd Period
./scripts/install.sh
```

Skrypt zbuduje aplikację (universal: Apple Silicon + Intel), zainstaluje ją w `/Applications` i uruchomi. W pasku menu pojawi się ikona 🔔.

### Sposób 2: gotowa aplikacja z Releases

1. Pobierz `Period-<wersja>.zip` z [**Releases**](https://github.com/gaddlyfr/Period/releases/latest), rozpakuj i przeciągnij `Period.app` do **Aplikacji**.
2. Aplikacja nie jest notaryzowana przez Apple, więc przy pierwszym uruchomieniu macOS ją zablokuje. Otwórz **Ustawienia systemowe → Prywatność i ochrona**, przewiń do sekcji **Ochrona** i kliknij **„Otwórz mimo to”**. Albo w Terminalu:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Period.app
   ```

### Sposób 3: ręczne budowanie

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Period -configuration Debug build
open build/Debug/Period.app
```

Testy: `xcodebuild -scheme Period test` albo `./scripts/check.sh`.

## Pierwsze uruchomienie

1. Kliknij 🔔 w pasku menu.
2. Wpisz **login i hasło do Librus Synergia** (konto ucznia lub rodzica) i kliknij **Zaloguj**. Możesz też najpierw kliknąć **„Wypróbuj na przykładowym planie”**.
3. Gdy macOS zapyta o **powiadomienia**, zezwól, jeśli chcesz dostawać informacje o zastępstwach.
4. W **Ustawieniach** (⌘,) możesz włączyć przypomnienia przed lekcją i uruchamianie po zalogowaniu.

## Rozwiązywanie problemów

- **„Librus odrzucił login lub hasło”** — sprawdź dane, logując się na [synergia.librus.pl](https://synergia.librus.pl). Login do Synergii to zwykle numer z literą `u` (uczeń) albo bez niej (rodzic).
- **„Librus prosi o weryfikację captcha”** — zaloguj się raz w przeglądarce na synergia.librus.pl i spróbuj ponownie w Period.
- **„Szkoła nie opublikowała jeszcze planu”** — szkoła nie udostępniła planu w Librusie (np. w wakacje).
- **„Nie udało się zalogować… brak ciasteczka sesji”** — Librus mógł zmienić sposób logowania. Zgłoś problem w zakładce Issues.
- **Błąd `resource fork, Finder information…` przy budowaniu** — projekt leży w folderze iCloud (Biurko, Dokumenty). Użyj `./scripts/install.sh` albo sklonuj projekt poza iCloud, np. do `~/Developer`.

## Jak to działa

Logowanie odtwarza przepływ z przeglądarki (stan na 2026 r., na podstawie projektów open source):

1. `GET synergia.librus.pl/loguj/portalRodzina` → przekierowanie na stronę autoryzacji `api.librus.pl/OAuth/Authorization?client_id=46`
2. `POST` formularza (`action=login`, `login`, `pass`) → `{"status":"ok","goTo":"/OAuth/Authorization/2FA?…"}`
3. przekierowania aż do ciasteczka sesji `oauth_token` na `synergia.librus.pl`
4. dane z `synergia.librus.pl/gateway/api/2.0/`: `Timetables?weekStart=…`, `Subjects`, `Users`, `Classrooms`, `VirtualClasses`

Sesja wygasa po ok. 10 min bezczynności. Period odnawia ją przez `/refreshToken`, a jeśli to nie zadziała, loguje się ponownie hasłem z Pęku kluczy.

Cały przepływ, w tym wygaśnięcie sesji, złe hasło i brak planu, jest przetestowany na atrapie serwera (`PeriodTests/LibrusClientFlowTests.swift`).

## Struktura

```
Period/
├── project.yml
├── Period/
│   ├── App/          PeriodApp (pasek menu), AppModel
│   ├── Librus/       LibrusClient (logowanie, sesja, bramka), TimetableParser
│   ├── Models/       Lesson, kalendarz szkolny
│   ├── Schedule/     ScheduleEngine (co teraz), ChangeDetector, plan demo
│   ├── Services/     Pęk kluczy, pamięć podręczna planu, powiadomienia
│   ├── Views/        okienko z planem, logowanie, ustawienia, motyw
│   └── Resources/
├── PeriodTests/     testy + przykładowe odpowiedzi Librusa (Fixtures)
└── scripts/          install.sh, check.sh, generate_icon.swift
```

## Licencja

MIT — szczegóły w pliku [LICENSE](LICENSE).
