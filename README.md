# Jasność monitora

Monitor zewnętrzny sam dopasowuje jasność do MacBooka. Mac się przyciemnia, monitor też. Do tego kolorowa ramka wokół ekranu, gdy Claude Code skończył albo czegoś od Ciebie potrzebuje.

*[English below](#english)*

## Co robi

- **Jasność jak na Macu.** Apka czyta podświetlenie MacBooka i ustawia prawdziwe podświetlenie monitora (DDC/CI), płynnie.
- **Tryb OLED.** Głębsza czerń i mocniejszy kontrast obrazu. To nadal LCD, więc prawdziwej czerni OLED nie będzie.
- **Ramka Claude** (opcjonalna): 🟠 czeka na zgodę, 🔵 ma pytanie, 🔴 błąd, 🟢 skończył.
- **Lekka.** Ok. 0,1% procesora i 17 MB RAM (zmierzone na M2 Pro). Bez monitora śpi.

## Z jakim monitorem zadziała

| Monitor | Jasność | Tryb OLED | Presety i profil kolorów |
|---|---|---|---|
| Lenovo ThinkVision T24i-10 | ✅ sprawdzone | ✅ | ✅ |
| Inny z włączonym DDC/CI | powinno działać, niesprawdzone | tylko krzywa kontrastu | ❌ |
| Bez DDC/CI (część telewizorów, hubów i adapterów) | ❌ | ❌ | ❌ |

Potrzebujesz MacBooka z Apple Silicon (M1 lub nowszy); jasność bierze się z jego ekranu, więc klapa musi być otwarta. Sprawdzone na M2 Pro i macOS 27. Ramka Claude wymaga macOS 15 lub nowszego.

Steruje jednym monitorem naraz.

## Instalacja

W Terminalu:

```bash
git clone https://github.com/Hruszka/JasnoscMonitora.git ~/JasnoscMonitora
```

```bash
~/JasnoscMonitora/install.sh
```

Z ramką dla Claude Code:

```bash
~/JasnoscMonitora/install.sh --claude
```

Folderu po instalacji nie usuwaj, bo ramka korzysta ze skryptu w środku. Jeśli brakuje narzędzi Apple, instalator powie, co wpisać.

## Nie działa?

- **„Monitor nie odpowiada”**: włącz DDC/CI w menu monitora i podłącz go kablem bez huba.
- **Jasność się nie zmienia**: niektóre tryby obrazu (np. sRGB) ją blokują. Zmień tryb w menu monitora.
- **Monitor jaśniejszy lub ciemniejszy niż Mac**: przesuń suwak w menu apki. Możesz też podać jasność maksymalną swojego monitora w nitach i uruchomić apkę ponownie:

```bash
defaults write io.github.hruszka.jasnoscmonitora monMax -float 350
```

## Odinstalowanie

Przywraca jasność monitora sprzed instalacji i usuwa hooki Claude:

```bash
~/JasnoscMonitora/uninstall.sh
```

## Warto wiedzieć

Apka używa prywatnych funkcji macOS (`IOAVService`, `DisplayServices`), więc aktualizacja systemu może ją zepsuć. Niczego nie wysyła do internetu. Używasz na własną odpowiedzialność.

## English

Menu bar app for Apple Silicon MacBooks that makes an external monitor follow the built-in display's brightness over DDC/CI. It also has an optional "deeper blacks" mode and a colored screen border that shows when Claude Code is done or needs you. The menu is in Polish.

Tested only on a Lenovo ThinkVision T24i-10 with an M2 Pro on macOS 27. Other DDC/CI monitors should work for brightness, but are untested. Install with the commands above; add `--claude` for the Claude Code border. It uses private macOS APIs, so a system update may break it.

MIT license.
