# Flatpak

Wolkenfunk als Flatpak, App-ID `org.wolkenfunk.Wolkenfunk`. Veröffentlicht wird es in unserer
eigenen Flatpak-Paketquelle auf pkg.wolkenfunk.org, nicht auf Flathub (unten „Warum nicht Flathub“). Gebaut wird vollständig aus dem Quellcode und
ohne Netz: der Rust-Kern (napi-Modul) mit cargo, die Electron-App mit npm, electron-vite und
electron-builder (`--dir`, also ohne AppImage/deb).

| Datei | Zweck |
|---|---|
| `org.wolkenfunk.Wolkenfunk.yml` | Manifest: Runtime `org.freedesktop.Platform` 26.08, Basis `org.electronjs.Electron2.BaseApp`, SDK-Erweiterungen node24 und rust-stable, Berechtigungen (jede kommentiert) |
| `wolkenfunk.sh` | Startskript `/app/bin/wolkenfunk`, startet Electron über `zypak-wrapper` (Chromium-Sandbox im Flatpak) |
| `org.wolkenfunk.Wolkenfunk.desktop` | Starter; `StartupWMClass` = Wayland-app_id aus `desktopName` in `package.json` |
| `update-sources.sh` | erzeugt `generated-sources.json` (npm, inkl. Electron-Zip) und `cargo-sources.json` (Crates) aus den Lockfiles |
| `../linux/org.wolkenfunk.Wolkenfunk.metainfo.xml` | AppStream-Daten (gemeinsam mit den anderen Linux-Paketen) |

Die beiden generierten JSON-Dateien sind hier per `.gitignore` ausgenommen;
`desktop/scripts/release-flatpak.sh` erzeugt sie neu, sobald sich eine Lock-Datei geändert hat.

## Quellen neu erzeugen
Nach jeder Änderung an `desktop/package-lock.json` oder `core/Cargo.lock`:
```
desktop/packaging/flatpak/update-sources.sh      # braucht git und uv
```

## Lokal bauen und testen
Einmalig: `flatpak install --user flathub org.flatpak.Builder`.
```
cd desktop/packaging/flatpak
flatpak run org.flatpak.Builder --user --force-clean --install-deps-from=flathub \
  --repo=repo --install build-dir org.wolkenfunk.Wolkenfunk.yml
flatpak run org.wolkenfunk.Wolkenfunk
flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest org.wolkenfunk.Wolkenfunk.yml
flatpak run --command=flatpak-builder-lint org.flatpak.Builder repo repo
flatpak uninstall --user org.wolkenfunk.Wolkenfunk
```
Das Manifest baut lokal aus dem Arbeitsverzeichnis (`type: dir`). Bau-Ordner legt ihr besser
außerhalb des Repos an; `build-dir`, `repo` und `.flatpak-builder` in diesem Ordner lässt das
Manifest beim Kopieren aus, ebenso `.env`.

## Veröffentlichen

`desktop/scripts/release-flatpak.sh` (Kanal `flatpak` in `scripts/release.sh`, docs/release.md):

1. erzeugt bei Bedarf die Quellenlisten neu,
2. exportiert den Commit mit `git archive` nach `~/.cache/wolkenfunk/flatpak-build` und baut dort
   offline (`FLATPAK_JOBS`, Standard 2, schont den schwachen Bau-Rechner),
3. übernimmt den Bau in das veröffentlichte OSTree-Repository (Zweig `stable`, x86_64), signiert
   Commit und Übersicht mit dem Schlüssel der APT-Quelle, erzeugt Deltas und behält die letzten
   drei Stände,
4. schreibt `wolkenfunk.flatpakref`, `wolkenfunk.flatpakrepo` und `SHA256SUMS` und lädt alles nach
   `pkg.wolkenfunk.org/flatpak/`.

Mit `DRY_RUN=1` und einem eigenen `PKG_STAGE` bleibt alles lokal.

**So installieren Nutzer:**
```
flatpak install https://pkg.wolkenfunk.org/flatpak/wolkenfunk.flatpakref
```
Die Datei richtet die Paketquelle `wolkenfunk` ein und bringt ihren Schlüssel mit. Die
Laufzeitumgebung kommt von Flathub; fehlt Flathub als Quelle, bietet Flatpak an, sie einzurichten.
Updates kommen mit `flatpak update` und über die Software-Center.

**Prüfen nach einer Veröffentlichung:**
```
flatpak install --user https://pkg.wolkenfunk.org/flatpak/wolkenfunk.flatpakref
flatpak info org.wolkenfunk.Wolkenfunk        # Version und Commit
flatpak run org.wolkenfunk.Wolkenfunk
```

## Warum nicht Flathub

Stand Dezember 2026 (docs.flathub.org, „Requirements“):
- Flathub nimmt keine Manifeste an, die mit KI geschrieben oder mit ihrer Hilfe entstanden sind,
  und keine Einreichungen, die ein KI-Werkzeug öffnet oder beantwortet. Dieses Projekt entsteht
  mit KI-Hilfe, auch dieses Manifest.
- Flathub verlangt eine vollständige englische Fassung von Oberfläche, Starter und Metainfo, ohne
  Maschinenübersetzung. Wolkenfunk gibt es bisher nur auf Deutsch.

Wer Wolkenfunk trotzdem dort haben möchte, müsste es selbst und von Hand einreichen und pflegen.

Updates: Das AppImage-Selbstupdate der App läuft nur, wenn `APPIMAGE` gesetzt ist, im Flatpak also
nie. Flatpak-Nutzer bekommen Updates über die Paketquelle.
