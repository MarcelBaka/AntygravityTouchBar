# Antygravity touch bar app

Natywna aplikacja macOS (Swift · AppKit · Core Animation), która pokazuje na Touch Barze MacBooka Pro na żywo stan agenta w **Antigravity App** (`v2.42+`).

* **Tryb v1 (A — pasywny):** zero blokowania pętli agenta w `PreToolUse`, zero pollingu. Przy pytaniu `ask_question` pasek podświetla się na niebiesko i przycisk **Open Antigravity ↗** przenosi do aplikacji.
* **Źródło danych:** oficjalne **Native Hooks** (`~/.gemini/config/plugins/antygravity-touch-bar/hooks.json`) → szybki helper `agytb` (`Foundation`-only, zawsze exit `0`) → atomowe JSON-y + `notify_post` + `FSEvents`, uzupełnione o `git` (`.git/HEAD`, `git status` z throttlingiem `5 s`).
* **Energia:** animacje w pętli działają jako `CAAnimation` w render serverze; jedyny timer to `1 Hz` podczas pracy / oczekiwania.
* **Współpraca z [Claude-TouchBar](https://github.com/MarcelBaka/Claude-TouchBar) (`v1.4+`):** oba programy współpracują obok siebie bez zasłaniania się:
  * W stanie zwiniętym obie ikony (Gemini i Claude) siedzą obok siebie w Control Stripie.
  * Gdy `Claude-TouchBar` działa w tle, pasek Antigravity automatycznie zwęża się do `692 pt` (zegar i projekt nie chowają się pod ikoną Claude), a obok statusu pojawia się żywa pigułka statusu Claude (oraz inline przyciski **`Deny` / `Allow`** dla próśb o uprawnienia `permission`/`plan`, zapisujące `requests/<id>.response.json` + `com.claudetouchbar.response`).
  * `Claude-TouchBar v1.4` wykrywa `Antygravity touch bar app`, nie wyskakuje nad nim automatycznie i przy ręcznym rozwinięciu też trzyma Control Strip widoczny (`692 pt`).
  * Stuknięcie w pigułkę Claude zwija pasek Antigravity, aby otworzyć pełny widok Claude (np. limity i pytania wielokrotnego wyboru). *(macOS `DFRFoundation` pozwala rozwinąć naraz tylko jeden system-modal Touch Bar.)*
* **Bez Touch Bara:** pływające okno podglądu `PreviewPanel` 1:1 + `Demo Mode`.

## Pobieranie (macOS — Universal: Intel + Apple Silicon)

Najnowszą gotową paczkę pobierzesz z zakładki **[Releases](https://github.com/MarcelBaka/AntygravityTouchBar/releases/latest)**:

* **[Pobierz DMG (Universal)](https://github.com/MarcelBaka/AntygravityTouchBar/releases/latest/download/Antygravity-Touch-Bar-Universal.dmg)** — otwórz i przeciągnij `Antygravity touch bar app.app` do `/Applications`.
* **[Pobierz ZIP (Universal)](https://github.com/MarcelBaka/AntygravityTouchBar/releases/latest/download/Antygravity-Touch-Bar-Universal.zip)** — rozpakuj i przenieś do `/Applications`.

### Szybka instalacja bez komunikatu Gatekeepera (Terminal)

Aplikacja jest podpisana **ad-hoc** (bez płatnego certyfikatu Apple Developer ID / notarializacji), więc pliki pobrane przez przeglądarkę dostają kwarantannę macOS. Najprościej zainstalować ją z Terminala:

```bash
curl -fsSL -o /tmp/agytb.zip "https://github.com/MarcelBaka/AntygravityTouchBar/releases/latest/download/Antygravity-Touch-Bar-Universal.zip" \
  && rm -rf "/Applications/Antygravity touch bar app.app" \
  && ditto -x -k /tmp/agytb.zip /Applications \
  && rm -f /tmp/agytb.zip \
  && xattr -dr com.apple.quarantine "/Applications/Antygravity touch bar app.app" \
  && open "/Applications/Antygravity touch bar app.app"
```

### Jeśli pobrałeś plik w Chrome/Safari

Gdy zobaczysz komunikat *„Apple nie może sprawdzić, czy nie zawiera złośliwego oprogramowania”*:

* **Bez Terminala (macOS Ventura+):** kliknij **OK**, otwórz **Ustawienia systemowe → Prywatność i ochrona**, przewiń na dół i kliknij **Otwórz mimo to** przy `Antygravity touch bar app`.
* **Przez Terminal:**
  ```bash
  xattr -dr com.apple.quarantine "/Applications/Antygravity touch bar app.app"
  open "/Applications/Antygravity touch bar app.app"
  ```

Po uruchomieniu kliknij ikonę w pasku menu i wybierz **Connect to Antigravity…**.

## Wymagania

* macOS `13.0+` dla `Antigravity.app` (sama aplikacja buduje się z targetem `10.15` Intel / `11.0` Apple silicon)
* Do kompilacji ze źródeł: Command Line Tools (Swift `5.7+`; przetestowano na Swift `5.8.1`, bez Xcode)

## Build i testy

```bash
swift build                   # wymaga pełnego Xcode
swift test                    # wymaga pełnego Xcode
scripts/build-app.sh          # buduje build/Antygravity touch bar app.app (ad-hoc signed; działa na samych CLT przez swiftc)
scripts/build-app.sh --dmg --zip
scripts/build-app.sh --install
```

## Połączenie z Antigravity App

Z menu w pasku menu wybierz **Connect to Antigravity…**, albo z terminala:

```bash
"/Applications/Antygravity touch bar app.app/Contents/Helpers/agytb" install
"/Applications/Antygravity touch bar app.app/Contents/Helpers/agytb" uninstall
"/Applications/Antygravity touch bar app.app/Contents/Helpers/agytb" status
```

Instalator tworzy izolowany plugin w `~/.gemini/config/plugins/antygravity-touch-bar/` i zapisuje kopie zapasowe w `~/Library/Application Support/AntygravityTouchBar/backups/`. Nie modyfikuje istniejącego `~/.gemini/config/hooks.json`.

## Testy wizualne offscreen

```bash
"build/Antygravity touch bar app.app/Contents/MacOS/AntygravityTouchBar" --snapshot /tmp/agytb-snap
"build/Antygravity touch bar app.app/Contents/MacOS/AntygravityTouchBar" --snapshot-customizer /tmp/agytb-customizer.png
```

---

<sub>Not affiliated with or endorsed by Google. Inspired by Claude Touch Bar (MIT, Dawid Drzewiecki) — see `THIRD_PARTY_NOTICES.md`.</sub>
