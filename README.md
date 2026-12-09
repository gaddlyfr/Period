<p align="center">
  <img src="docs/logo.png" width="160" alt="Logo MacClass">
</p>

<h1 align="center">MacClass</h1>

<p align="center">
  Plan lekcji i zastępstwa z Librusa w pasku menu macOS.<br>
  macOS 14+ · Apple Silicon i Intel
</p>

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
- **Odliczanie:** do końca lekcji dziś, do weekendu (według Twojego planu), do przerwy świątecznej, do ferii (datę ustawiasz w ustawieniach, bo zależy od województwa) i do wakacji.
- **Aktualizacje:** raz dziennie sprawdza na GitHubie, czy jest nowa wersja, i pokazuje baner z przyciskiem **Pobierz** (można wyłączyć).
- **Język:** polski i angielski, wybierany automatycznie według ustawień systemu.
- **Działa offline:** ostatnio pobrany plan jest zapisany na dysku. Odświeżanie co 30 min i po wybudzeniu Maca.
- **Tryb demo** z przykładowym planem, do wypróbowania bez konta.

## Prywatność i bezpieczeństwo

- Hasło jest zapisywane wyłącznie w **Pęku kluczy macOS** i wysyłane tylko do `api.librus.pl` przy logowaniu.
- Pobrany plan leży w `~/Library/Application Support/MacClass/timetable.json` z prawami tylko dla Ciebie (600).
- Bez telemetrii. Aplikacja łączy się wyłącznie z serwerami Librusa i z GitHubem (raz dziennie sprawdza, czy jest nowa wersja — można wyłączyć).
- „Wyloguj” w ustawieniach usuwa hasło, sesję i zapisany plan.

> ⚠️ MacClass **nie jest powiązany z Librusem**. Korzysta z nieoficjalnego API Librus Synergia (to samo logowanie co w przeglądarce). Jeśli Librus zmieni sposób logowania, aplikacja może chwilowo przestać pobierać plan. Ostatnio pobrany plan zostaje wtedy dostępny.

## Instalacja

### Sposób 1: skrypt instalacyjny (zalecany)

Wymaga **Xcode** (z App Store) i [Homebrew](https://brew.sh) (skrypt sam doinstaluje XcodeGen).

```bash
git clone https://github.com/gaddlyfr/MacClass.git
cd MacClass
./scripts/install.sh
```

Skrypt zbuduje aplikację (universal: Apple Silicon + Intel), zainstaluje ją w `/Applications` i uruchomi. W pasku menu pojawi się ikona 🔔.

### Sposób 2: gotowa aplikacja z Releases

1. Pobierz `MacClass-<wersja>.zip` z [**Releases**](https://github.com/gaddlyfr/MacClass/releases/latest), rozpakuj i przeciągnij `MacClass.app` do **Aplikacji**.
2. Aplikacja nie jest notaryzowana przez Apple, więc przy pierwszym uruchomieniu macOS ją zablokuje. Otwórz **Ustawienia systemowe → Prywatność i ochrona**, przewiń do sekcji **Ochrona** i kliknij **„Otwórz mimo to”**. Albo w Terminalu:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MacClass.app
   ```

### Sposób 3: ręczne budowanie

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme MacClass -configuration Debug build
open build/Debug/MacClass.app
```

Testy: `xcodebuild -scheme MacClass test` albo `./scripts/check.sh`.

## Pierwsze uruchomienie

1. Kliknij 🔔 w pasku menu.
2. Wpisz **login i hasło do Librus Synergia** (konto ucznia lub rodzica) i kliknij **Zaloguj**. Możesz też najpierw kliknąć **„Wypróbuj na przykładowym planie”**.
3. Gdy macOS zapyta o **powiadomienia**, zezwól, jeśli chcesz dostawać informacje o zastępstwach.
4. W **Ustawieniach** (⌘,) możesz włączyć przypomnienia przed lekcją i uruchamianie po zalogowaniu.

## Rozwiązywanie problemów

- **„Librus odrzucił login lub hasło”** — sprawdź dane, logując się na [synergia.librus.pl](https://synergia.librus.pl). Login do Synergii to zwykle numer z literą `u` (uczeń) albo bez niej (rodzic).
- **„Librus prosi o weryfikację captcha”** — zaloguj się raz w przeglądarce na synergia.librus.pl i spróbuj ponownie w MacClass.
- **„Szkoła nie opublikowała jeszcze planu”** — szkoła nie udostępniła planu w Librusie (np. w wakacje).
- **„Nie udało się zalogować… brak ciasteczka sesji”** — Librus mógł zmienić sposób logowania. Zgłoś problem w zakładce Issues.
- **Błąd `resource fork, Finder information…` przy budowaniu** — projekt leży w folderze iCloud (Biurko, Dokumenty). Użyj `./scripts/install.sh` albo sklonuj projekt poza iCloud, np. do `~/Developer`.

## Jak to działa

Logowanie odtwarza przepływ z przeglądarki (stan na 2026 r., na podstawie projektów open source):

1. `GET synergia.librus.pl/loguj/portalRodzina` → przekierowanie na stronę autoryzacji `api.librus.pl/OAuth/Authorization?client_id=46`
2. `POST` formularza (`action=login`, `login`, `pass`) → `{"status":"ok","goTo":"/OAuth/Authorization/2FA?…"}`
3. przekierowania aż do ciasteczka sesji `oauth_token` na `synergia.librus.pl`
4. dane z `synergia.librus.pl/gateway/api/2.0/`: `Timetables?weekStart=…`, `Subjects`, `Users`, `Classrooms`, `VirtualClasses`

Sesja wygasa po ok. 10 min bezczynności. MacClass odnawia ją przez `/refreshToken`, a jeśli to nie zadziała, loguje się ponownie hasłem z Pęku kluczy.

Cały przepływ, w tym wygaśnięcie sesji, złe hasło i brak planu, jest przetestowany na atrapie serwera (`MacClassTests/LibrusClientFlowTests.swift`).

## Struktura

```
MacClass/
├── project.yml
├── MacClass/
│   ├── App/          MacClassApp (pasek menu), AppModel
│   ├── Librus/       LibrusClient (logowanie, sesja, bramka), TimetableParser
│   ├── Models/       Lesson, kalendarz szkolny
│   ├── Schedule/     ScheduleEngine (co teraz), ChangeDetector, plan demo
│   ├── Services/     Pęk kluczy, pamięć podręczna planu, powiadomienia
│   ├── Views/        okienko z planem, logowanie, ustawienia, motyw
│   └── Resources/
├── MacClassTests/     testy + przykładowe odpowiedzi Librusa (Fixtures)
└── scripts/          install.sh, check.sh, generate_icon.swift
```

## Licencja

MIT — szczegóły w pliku [LICENSE](LICENSE).
