# Releases

So entsteht eine neue Version von Wolkenfunk für alle Plattformen, und so kommt sie zu den Nutzern.
Für jeden Schritt gibt es ein Skript, von Hand kommt nichts dazu.

## Kanäle und Updates

| Plattform | Paket | Woher | Updates |
|---|---|---|---|
| Windows | NSIS-Installer `.exe`, pro Benutzer, ohne Admin | pkg.wolkenfunk.org/windows | **aktualisiert sich selbst** (electron-updater, `latest.yml`) |
| macOS | `.dmg`, universal, mit Developer ID signiert und von Apple notarisiert | pkg.wolkenfunk.org/mac | **aktualisiert sich selbst** (`latest-mac.yml`, ein `.zip` der App) |
| Linux | `.deb` mit APT-Paketquelle | pkg.wolkenfunk.org/apt | über `apt upgrade` |
| Linux | AppImage | pkg.wolkenfunk.org/appimage | **aktualisiert sich selbst** (`latest-linux.yml`) |
| Linux | Flatpak | pkg.wolkenfunk.org/flatpak (eigene Paketquelle, nicht Flathub) | über Flatpak: `flatpak update` bzw. das Software-Center |
| Android | App Bundle | Google Play | über Google Play |
| Android | APK, signiert | pkg.wolkenfunk.org/android | keine (neue APK installieren) |
| iOS | App Store | App Store Connect über Codemagic | über den App Store |

Selbst aktualisieren sich nur Pakete ohne Paketverwaltung dahinter. Das prüft `desktop/src/main/update.ts`:
- Linux nur mit `APPIMAGE`.
- Windows nur, wenn die App verpackt ist.
- macOS nur mit Developer-ID-Signatur. Die App erkennt das an `app-update.yml` in ihren Ressourcen: Diese Datei mit der Adresse des Feeds legt nur der signierte Bau hinein. Ein ad-hoc signierter Bau (Fork, Entwicklerbau, die Versionen bis 0.6.15) hat sie nicht und fragt nie nach Updates. macOS würde ein Update dort ohnehin ablehnen.
- Ein `.deb` oder Flatpak aktualisiert sich nie selbst.

**IDs:**
- Desktop `org.wolkenfunk.Wolkenfunk` (Flatpak, Desktop-Datei, Windows AppUserModelId).
- Android und iOS `org.wolkenfunk.app`.

## Aufbau von pkg.wolkenfunk.org

```
apt/        signiertes APT-Repo (dists/, pool/), wolkenfunk.asc, wolkenfunk.sources, wolkenfunk_amd64.deb →
appimage/   Wolkenfunk-X.Y.Z-x86_64.AppImage, latest-linux.yml, Wolkenfunk-x86_64.AppImage →
flatpak/    repo/ (signiertes OSTree-Repository, Zweig stable), wolkenfunk.flatpakref, wolkenfunk.flatpakrepo
windows/    Wolkenfunk-Setup-X.Y.Z.exe(.blockmap), latest.yml, Wolkenfunk-Setup.exe →
mac/        Wolkenfunk-X.Y.Z-universal.dmg, Wolkenfunk.dmg →, Wolkenfunk-X.Y.Z-universal-mac.zip(.blockmap), latest-mac.yml
android/    wolkenfunk-X.Y.Z[-abi].apk, wolkenfunk.apk →
latest.json neueste Version je Kanal mit Größe und SHA-256
```

- **Feste Links** (`→`, Symlink auf die neueste Datei) verlinkt die Webseite. Sie ändern sich nie.
- **Aufbewahrung:** Jeder Ordner behält die letzten 3 Versionen und hat eine `SHA256SUMS`. Im Flatpak-Repository sind es die letzten 3 Stände des Zweigs.
- **Server:** Die Dateien liegen statisch auf dem Webserver der Webseite. Betrieb und Zugang sind in der Server-Doku beschrieben, nicht hier.

## Eine Version veröffentlichen

1. **Stand prüfen:** main ist fertig, gepusht und getestet. Die Bot-Tests der Plattformen sind grün.
2. **Probelauf:** `DRY_RUN=1 scripts/release.sh X.Y.Z` baut alles und legt es in `~/.cache/wolkenfunk/pkg` ab.
   - Ohne Commit, Tag oder Upload, der Arbeitsbaum bleibt unverändert.
   - Windows braucht dafür einen CI-Lauf.
3. **Echter Lauf:** `scripts/release.sh X.Y.Z [development|stable]`. Das Skript:
   1. prüft: main, sauber, gleich `origin/main`, Tag noch frei,
   2. setzt die Version mit `scripts/set-version.sh`: Desktop, Android `versionCode = X*10000+Y*100+Z`, iOS-Build-Nummer gleich, AppStream-`<release>`,
   3. committet „Release X.Y.Z“, setzt den Tag `vX.Y.Z` und pusht. Der Tag startet die Windows-CI (`.github/workflows/desktop-windows.yml`),
   4. führt die Kanäle nacheinander aus:

      | Kanal | Skript | Was es tut |
      |---|---|---|
      | Linux | `desktop/scripts/release-linux.sh` | baut `.deb` und AppImage, nimmt das Paket ins APT-Repo auf, signiert, lädt hoch |
      | Android | `android/scripts/release-android.sh` | `assembleRelease`, signiert mit dem Release-Schlüssel, lädt hoch |
      | macOS | `desktop/scripts/release-mac.sh` | synchronisiert zum Mac-Host, baut dort, holt die `.dmg`, lädt hoch. Mit `MAC_SIGN=1` signiert, notarisiert und geprüft, dazu `.zip` und `latest-mac.yml` für den Updater, siehe „macOS signieren“ |
      | Windows | `desktop/scripts/release-windows.sh` | wartet auf die CI, holt die Artefakte per `gh run download`, lädt hoch |
      | Flatpak | `desktop/scripts/release-flatpak.sh` | baut das Flatpak offline aus dem Commit, signiert, legt es in die eigene Paketquelle, lädt hoch (`desktop/packaging/flatpak/README.md`) |

   5. schreibt zum Schluss `latest.json`.

   **Linux und glibc:** `.deb` und AppImage müssen auch auf älteren Distributionen starten als dem Bau-Rechner.
   - Der Rust-Kern wird darum im Release mit `cargo zigbuild` gegen glibc 2.31 gelinkt (`desktop/scripts/build-core.sh`, andere Grenze mit `GLIBC_BASE`). Dafür braucht der Bau-Rechner `cargo-zigbuild` und `zig` in `~/.local/bin`.
   - `desktop/scripts/check-glibc.sh` prüft die Datei nach dem Bau und noch einmal im fertigen `.deb` und AppImage. Ist sie zu neu, bricht `release-linux.sh` vor dem Upload ab.
   - Das `.deb` verlangt `libc6 (>= 2.31)`.
   - Entwicklungsbauten laufen weiter mit `cargo build`. Flatpak bringt seine eigene glibc mit und braucht das alles nicht.
   Das Flatpak steht am Ende: Sein Bau dauert am längsten, und bricht er ab, sind die anderen Kanäle schon veröffentlicht.
4. **Kanäle einzeln:** Bricht ein Kanal ab, geht es mit `ONLY=mac,windows scripts/release.sh X.Y.Z` weiter. Vorher Tag und Commit entfernen oder das Kanal-Skript direkt aufrufen. Jedes Kanal-Skript läuft auch allein, mit `DRY_RUN=1` und `SKIP_BUILD=1`.
5. **Google Play:** nur nach Absprache, nach dem echten Lauf.
   - Aus dem Tag ein App Bundle bauen: `./gradlew :app:bundleRelease` in `android/`, signiert mit dem Upload-Schlüssel, mit `TALK_PUSH_PROXY_URL` wie bei der APK.
   - Das Bundle über die Google Play Developer API in die Produktion laden. Google prüft die Version, danach erscheint sie von selbst.
   - Google signiert die ausgelieferte App mit demselben Schlüssel wie unsere APK. Wer die APK hat, kann deshalb zu Google Play wechseln, ohne die App zu löschen, und umgekehrt.
6. **iOS:** über Codemagic, Tag `ios-vX.Y.Z` oder manuell. Nur nach Absprache, TestFlight oder App Store nicht automatisch.
7. **Flathub:** dort steht Wolkenfunk nicht (`desktop/packaging/flatpak/README.md`, „Warum nicht Flathub“). Das Flatpak kommt aus der eigenen Paketquelle, siehe oben.
8. **Prüfen:**
   - Alle festen Links liefern 200.
   - `latest.json` zeigt die neue Version.
   - Ein installiertes AppImage, Windows oder eine signierte Mac-App meldet das Update und installiert es beim Beenden.

## Schlüssel

Im Repo steht kein Schlüssel und kein Passwort. Die Skripte lesen sie aus der Umgebung bzw. aus der gitignorierten `.env` (nur die genannten Variablen):

| Wofür | Wo | Variable |
|---|---|---|
| APT-Repo und Flatpak-Paketquelle signieren | `~/.config/wolkenfunk/apt-gnupg` (GnuPG-Home, ed25519, siehe `desktop/packaging/README.md`) | `WOLKENFUNK_GNUPGHOME` |
| Android-APK signieren | Keystore außerhalb des Repos | `WOLKENFUNK_KEYSTORE`, `WOLKENFUNK_KEYSTORE_PASSWORD`, `WOLKENFUNK_KEY_ALIAS`, `WOLKENFUNK_KEY_PASSWORD` |
| App Bundle für Google Play signieren und hochladen | Upload-Schlüssel (eigener Keystore) und Dienstkonto für die API, beide außerhalb des Repos | dieselben `WOLKENFUNK_*`-Variablen, für diesen Bau auf den Upload-Schlüssel gesetzt |
| Push in den mobilen Apps | Adresse des Push-Proxys (`push-proxy/`) und Firebase-Konfiguration | `TALK_PUSH_PROXY_URL` (auch in der Codemagic-Umgebung für iOS), `android/app/google-services.json` (nicht im Repo) |
| Mac-Host für den macOS-Build | SSH-Ziel | `MAC_HOST` |
| macOS signieren und notarisieren | Zertifikat im Schlüsselbund des Mac-Hosts, API-Schlüssel auf der Release-Maschine, siehe „macOS signieren“ | `MAC_SIGN`, `WOLKENFUNK_MAC_SIGN_ENV`, `WOLKENFUNK_ASC_ENV` |
| Upload | SSH-Zugang zum Paket-Server | `PKG_HOST`, `PKG_REMOTE` |
| iOS | Codemagic (App-Store-Connect-API-Key, Distribution-Zertifikat) | nur dort hinterlegt |
| Windows signieren | GitHub-Repo: Secrets und eine Variable, siehe „Windows signieren“ | nur dort hinterlegt |

**Alle Schlüssel sichern**, etwa im Passwortmanager:
- Ohne den Android-Schlüssel lassen sich installierte APKs nicht mehr aktualisieren.
- Ohne den APT-Schlüssel muss jeder Nutzer die Paketquelle neu einrichten. Das gilt auch für die Flatpak-Paketquelle, sie ist mit demselben Schlüssel signiert.

**Stand der Signaturen:**
- Windows: signiert, seit `WIN_SIGN` auf `1` steht (siehe unten). Die Versionen bis 0.6.14 sind unsigniert, dort zeigt SmartScreen „Unbekannter Herausgeber“.
- macOS: mit `MAC_SIGN=1` signiert und notarisiert (siehe unten). Die App öffnet sich dann ohne Umweg und aktualisiert sich selbst. Die Versionen bis 0.6.15 sind ad-hoc signiert: Dort fragt Gatekeeper beim ersten Öffnen, und wer sie hat, lädt die erste signierte Version einmal von Hand.

## Windows signieren

Die Windows-CI signiert mit Azure Artifact Signing (früher Trusted Signing), dem Zertifikat des Herausgebers. Dann zeigt Windows den Herausgeber statt „Unbekannter Herausgeber“.

**Schalter:** die Repo-Variable `WIN_SIGN`.
- `1`: Der Build signiert. Schlägt das Signieren fehl, schlägt der Build fehl.
- Alles andere oder nicht gesetzt: Der Build bleibt unsigniert, wie bisher.

**Repo-Secrets** (GitHub → Settings → Secrets and variables → Actions). Im Repo steht keiner dieser Werte:

| Secret | Inhalt |
|---|---|
| `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET` | Anmeldung des Dienstkontos, das nur signieren darf |
| `WIN_SIGN_ENDPOINT` | Adresse des Signierdiensts in der Region des Kontos |
| `WIN_SIGN_ACCOUNT` | Name des Signierkontos |
| `WIN_SIGN_PROFILE` | Name des Zertifikatprofils |
| `WIN_SIGN_PUBLISHER` | Name im Zertifikat (CN), genau so geschrieben |

**Ablauf:**
1. electron-builder signiert selbst (`win.azureSignOptions`, zusammengesetzt in `desktop/scripts/win-sign-config.cjs`): erst das Programm und die mitgelieferten Bibliotheken (`.dll` und unser Kern `talk_node.node`), dann Deinstallationsprogramm und Installer.
2. Erst danach entstehen Blockmap und `latest.yml`. Die Prüfsummen passen also zum signierten Installer. Deshalb wird nicht nachträglich signiert.
3. Der Schritt „Signature“ prüft:
   - Programm und Installer: Signatur gültig, mit Zeitstempel, auf den erwarteten Namen.
   - Alle mitgelieferten Programme und Bibliotheken sind signiert.
   - Der Updater nimmt den Installer als Update an (`desktop/scripts/win-verify-update.cjs`). Er vergleicht den Namen im Zertifikat mit dem Namen, den die App mitbringt. Ein Name mit Umlaut ist dabei schon gescheitert, deshalb prüft jeder Lauf es mit.

**Zu wissen:**
- **Zeitstempel:** Die Zertifikate gelten nur wenige Tage und erneuern sich von selbst. Der Zeitstempel hält die Signatur darüber hinaus gültig.
- **Updates:** Eine signierte Version nimmt nur Updates an, deren Installer auf denselben Namen signiert ist. Eine unsignierte Version nimmt jedes Update an, das zur Prüfsumme in `latest.yml` passt.
  - Nach der ersten signierten Version bleibt `WIN_SIGN` also auf `1`.
  - Ändert sich der Name im Zertifikat, müssen die Nutzer einmal von Hand neu installieren.
- **Secret läuft ab:** Das Secret des Dienstkontos hat ein Ablaufdatum. Danach schlägt der Build fehl, bis ein neues hinterlegt ist.
- **SmartScreen** kann bei den ersten Downloads trotz Signatur noch warnen, bis die Signatur bekannt ist. Dann steht dort aber der Herausgeber. Schneller geht es, wenn der Installer bei Microsoft eingereicht wird: https://www.microsoft.com/wdsi/filesubmission, als Softwareentwickler.
- **Smart App Control** (Windows 11) blockiert Bibliotheken, die weder signiert noch weit verbreitet sind. Deshalb sind auch die Bibliotheken signiert.
- **Prüfen am Gerät:** Rechtsklick auf die `.exe` → Eigenschaften → Digitale Signaturen. Unter Linux: `osslsigncode verify Wolkenfunk-Setup-X.Y.Z.exe`.

## Windows: Laufzeit und Ablage des Updaters

**Keine Visual-C++-Laufzeit nötig.** Der Kern (`talk_node.node`) bindet die C-Laufzeit statisch ein (`core/.cargo/config.toml`).
- Bis 0.6.16 brauchte er `VCRUNTIME140.dll`. Die gehört nicht zu Windows, sie kommt mit dem „Visual C++ Redistributable“, das andere Programme mitbringen. Auf einem frischen Windows brach die App beim Start ab: „Das angegebene Modul wurde nicht gefunden“.
- Der CI-Runner hat die Laufzeit, der Smoke-Test sieht den Fehler also nicht. Deshalb prüft der Schritt „No runtime that Windows lacks“ die Importe aller mitgelieferten Programme und Bibliotheken (`desktop/scripts/win-check-imports.cjs`).
- Wer 0.6.16 oder älter auf einem solchen Windows installiert hat, bekommt die Korrektur nicht per Update: Die App startet dort nicht, also sucht sie auch nicht. Dort hilft nur der neue Installer.
- **Eine veröffentlichte Version ersetzen:** `release-windows.sh` lehnt eine schon veröffentlichte Versionsnummer ab. `REPLACE_PUBLISHED=1` hebt das für einen bewussten Lauf auf, zusammen mit `RUN_ID=<CI-Lauf>`. Wer die Version schon installiert hat, merkt davon nichts (gleiche Nummer, kein Update); sein nächstes Update kann einmal der volle Installer sein statt des Unterschieds. Danach in `latest.json` auf dem Server Größe und SHA-256 des Windows-Eintrags nachziehen, das Kanal-Skript schreibt die Datei nicht. So ersetzt am 2026-11-30: 0.6.16 mit eingebundener C-Laufzeit.

**Ablage des Updaters:** `%LOCALAPPDATA%\wolkenfunk-updater`.
- `installer.exe` und `current.blockmap`: Kopie des Installers der installierten Version, rund 130 MB, und seine Blockmap. Aus beiden entsteht das nächste Update, geladen wird nur der Unterschied (gemessen: 10 bis 13 MB statt 130 MB). Sie bleiben liegen.
- `pending\`: das geladene Update, noch einmal rund 130 MB. Der Ordner bleibt, bis das Update beim Beenden installiert ist. Beim ersten Start danach löscht ihn die App: `update.ts` räumt auf, sobald der Feed meldet, dass die laufende Version die neueste ist. In einem Lauf, der ein neueres Update gefunden hat, löscht sie nichts.
- Bis 0.6.16 blieb `pending\` bis zum nächsten Update liegen, der Ordner hatte dann dauerhaft rund 260 MB. Jetzt sind es rund 124 MB, während ein Update wartet doppelt so viel.
- Sonst wächst nichts: Programmordner, `%APPDATA%\Wolkenfunk` und `%TEMP%` blieben über vier Updates in Folge gleich groß (2026-11-29, 0.6.14 → 0.6.15 → 0.6.16 → zwei Testbauten).
- Für den Teil-Download braucht der Server die Blockmap der neuen Version. Die der alten braucht er nur beim ersten Update nach einer Installation von Hand, danach liegt sie in der Ablage. Fehlt sie oder passt sie nicht zu `installer.exe`, lädt die App den ganzen Installer.
- Die Deinstallation entfernt das Programm und die Ablage des Updaters (`customUnInstall` in `desktop/packaging/windows/installer.nsh`). Die Einstellungen in `%APPDATA%\Wolkenfunk` bleiben mit Absicht (`deleteAppDataOnUninstall`).
- Bei einem Update und beim Drüberinstallieren läuft der alte Deinstaller ebenfalls, dann immer mit `/KEEP_APP_DATA`. Daran erkennt der Zusatz die echte Deinstallation: Ohne diese Prüfung würde er den Installer löschen, der gerade läuft, und die Grundlage des nächsten Teil-Downloads.
- Geprüft am 2026-11-30 in der Test-VM mit zwei Testbauten: 0.6.16 → Testbau 1 (`pending\` nach dem ersten Start weg), Testbau 1 von Hand drüber (Ablage bleibt), → Testbau 2 (Teil-Download 9,9 MB, `pending\` bleibt bei laufender App liegen, nach Installation und Start weg), Deinstallation über „Installierte Apps“ (Ablage weg, `%APPDATA%\Wolkenfunk` bleibt).

## macOS signieren

`desktop/scripts/release-mac.sh` signiert die App mit einem Zertifikat „Developer ID Application“ und lässt sie von Apple notarisieren. Dann öffnet macOS sie ohne Warnung, und sie aktualisiert sich selbst. Die App bleibt ein Download von pkg.wolkenfunk.org, der Mac App Store ist ein anderer Weg.

**Schalter:** `MAC_SIGN`.
- `1`: Der Bau signiert und notarisiert. Schlägt ein Schritt oder eine Prüfung fehl, wird nichts hochgeladen.
- Alles andere oder nicht gesetzt: Die App ist ad-hoc signiert, wie bisher, und ohne Updater. So baut auch ein Fork, ohne Zertifikat.

**Werte.** Im Repo steht keiner davon. Sie kommen aus der Umgebung oder aus zwei Dateien außerhalb des Repos (`SCHLÜSSEL=Wert` je Zeile):

| Datei | Variable | Inhalt |
|---|---|---|
| `WOLKENFUNK_MAC_SIGN_ENV` | `MAC_SIGN_SHA1` | SHA-1-Fingerabdruck des Zertifikats. Der Fingerabdruck statt des Namens, weil er eindeutig ist |
| | `MAC_SIGN_KEYCHAIN` | Schlüsselbund auf dem Mac-Host, in dem Zertifikat und Schlüssel liegen |
| | `MAC_SIGN_KEYCHAIN_PASSWORD` | sein Passwort |
| `WOLKENFUNK_ASC_ENV` | `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_FILE` | App-Store-Connect-API-Schlüssel des Teams, für den Notardienst |

`scripts/release.sh` liest `MAC_SIGN` und die beiden Dateipfade aus der `.env`. `MAC_UPDATE_URL` (nur Umgebung) setzt eine andere Adresse für den Update-Feed als pkg.wolkenfunk.org/mac, für einen Fork oder einen Test. Die Adresse steht in der signierten App und lässt sich danach nicht mehr ändern: Ein Bau mit Testadresse darf nie veröffentlicht werden.

**Auf dem Mac-Host**, einmal eingerichtet:
- Ein eigener Schlüsselbund nur für die Signatur, getrennt vom Anmelde-Schlüsselbund. Er steht in der Suchliste.
- `codesign` darf den Schlüssel ohne Rückfrage benutzen. Dann geht der Bau über SSH, ohne angemeldeten Benutzer am Bildschirm.
- Das Passwort des Schlüsselbunds und der API-Schlüssel liegen nicht auf dem Mac. Das Passwort kommt bei jedem Bau über die SSH-Sitzung, der API-Schlüssel bleibt auf der Release-Maschine.

**Ablauf:**
1. **App signieren.** Das Skript entsperrt den Schlüsselbund direkt vor dem Signieren, denn ein Schlüsselbund kann sich nach einigen Minuten wieder sperren, und der Kern baut länger. electron-builder signiert mit `desktop/scripts/mac-sign-config.cjs` jedes Programm und jede Bibliothek in der App, auch unseren Kern `talk_node.node`, dann die App. Mit Hardened Runtime und Zeitstempel.
2. **App notarisieren.** `desktop/scripts/mac-notarize.py` schickt die App als `.zip` von der Release-Maschine an Apples Notardienst und wartet auf das Urteil. Lehnt Apple ab, steht die Liste der Mängel in der Ausgabe. `xcrun stapler staple` heftet danach auf dem Mac das Ticket an die App. Damit prüft macOS sie auch ohne Netz.
3. **Verpacken.** Erst jetzt entstehen aus der fertigen App die `.dmg` für den Download und das `.zip` mit `latest-mac.yml` für den Updater (`--prepackaged`, es wird nichts neu signiert). Beide enthalten die App mit ihrem Ticket.
4. **`.dmg` notarisieren.** Die `.dmg` ist selbst signiert, geht ebenfalls an den Notardienst und bekommt ihr Ticket angeheftet. Sonst würde macOS beim Öffnen der geladenen Datei erst bei Apple nachfragen.
5. **Prüfen.** `desktop/scripts/mac-verify.sh` prüft auf dem Mac die Dateien, die hochgeladen werden:
   - `.dmg`: Signatur gültig, mit Zeitstempel, Ticket angeheftet, Gatekeeper meldet „Notarized Developer ID“.
   - App in der `.dmg`: Signatur gültig (`codesign --verify --deep --strict`), Hardened Runtime an, Ticket angeheftet, Gatekeeper meldet „Notarized Developer ID“. Die Adresse des Update-Feeds in der App ist die dieses Laufs: Ein Bau mit Testadresse, der noch auf dem Mac liegt, fällt hier durch.
   - Jedes Programm und jede Bibliothek in der App: für beide Prozessoren gebaut und gültig signiert, vom selben Team wie die App.
   - `.zip`: enthält dieselbe App wie die `.dmg`, und `latest-mac.yml` nennt genau diese Datei mit ihrer Prüfsumme.

**Updates:**
- Die App fragt beim Start und alle sechs Stunden `latest-mac.yml` ab, lädt das `.zip` im Hintergrund und installiert es beim Beenden. „Nach Updates suchen“ steht in „Über Wolkenfunk“.
- macOS (Squirrel.Mac, in Electron eingebaut) nimmt ein Update nur an, wenn es die Anforderung der laufenden App erfüllt („designated requirement“: dieselbe Bundle-ID, Developer ID desselben Teams). Ein Update mit fremder oder ad-hoc-Signatur wird abgelehnt, die laufende Version bleibt. `update.ts` meldet ein Update deshalb erst als bereit, wenn macOS es angenommen hat.
- Die App lädt immer das ganze `.zip`. Für einen Teil-Download müsste eine zweite Kopie des letzten `.zip` dauerhaft im Cache liegen, das spart sie sich. Nur 0.6.16 lädt ihr nächstes Update noch in Teilen und braucht dafür die `.zip.blockmap` in `mac/`.
- Aufräumen: Der Download liegt unter `~/Library/Caches/wolkenfunk-updater`, Squirrel.Mac arbeitet mit einer eigenen Kopie. Meldet der Feed, dass die laufende Version die neueste ist, löscht `update.ts` den Inhalt dieses Ordners, also beim ersten Start nach einem Update. Solange ein Update lädt oder auf das Beenden wartet, bleibt er liegen.
- Die App muss dafür an einem beschreibbaren Ort liegen, üblich in „Programme“. Aus der geöffneten `.dmg` heraus gestartet aktualisiert sie sich nicht.
- **Wechsel des Entwicklerkontos:** Ein Update, das ein anderes Team signiert hat, lehnt die App ab. Vor einem Wechsel braucht es deshalb eine Brückenversion: noch mit dem alten Zertifikat signiert, aber mit einer eigenen Anforderung, die beide Teams zulässt (`mac.requirements` in electron-builder, eine Datei für `codesign --requirements`). Squirrel.Mac prüft das Update zweimal gegen die Anforderung der installierten App, in der App (`SQRLUpdater.m`, `verifyUpdate:fromBundle:`) und im Installationshelfer ShipIt (`SQRLInstaller.m`, `codeSignatureForBundleAtURL:` auf die installierte App). Beide lesen die Anforderung aus deren Signatur (`SQRLCodeSignature.m`, `SecCodeCopyDesignatedRequirement`). Wer die Brückenversion überspringt, installiert einmal von Hand neu.

**Zu wissen:**
- **Entitlements:** Der signierte Bau nimmt `desktop/resources/entitlements.mac.signed.plist`, ohne `disable-library-validation`. App, Electron und Kern tragen dieselbe Team-Signatur, macOS prüft also jede Bibliothek, die die App lädt. Der ad-hoc-Bau braucht die Ausnahme weiter (`entitlements.mac.plist`), weil dort kein Team steht.
- **Wiederholen:** `SKIP_BUILD=1 MAC_SIGN=1` nimmt die Dateien, die auf dem Mac liegen. Trägt die `.dmg` ihr Ticket schon, wird sie nicht noch einmal eingereicht.
- **Eine veröffentlichte Version ersetzen:** Das Skript lehnt es ab, eine `.dmg` unter einer schon veröffentlichten Versionsnummer mit anderem Inhalt hochzuladen. `REPLACE_PUBLISHED=1` hebt das für einen bewussten Lauf auf. So hat die erste signierte `.dmg` (0.6.15, gebaut nach dem Tag aus `main`) die ad-hoc signierte derselben Version ersetzt; ihre Prüfsumme in `SHA256SUMS` hat sich dabei geändert.
- **Zertifikat läuft ab:** Es hat ein Ablaufdatum (`security find-certificate -c "Developer ID Application" -p | openssl x509 -noout -enddate` auf dem Mac-Host). Was davor signiert und notarisiert wurde, bleibt gültig, dank Zeitstempel. Ein neues Zertifikat desselben Teams erfüllt die Anforderung der installierten Apps, Updates laufen also weiter.
- **arm64:** Auf einem Mac-Host mit Intel-Prozessor lässt sich die arm64-Hälfte nicht starten. Sie wird dort nur an Signatur und Aufbau geprüft.
- **Prüfen am Gerät:** `spctl -a -vv -t open --context context:primary-signature Wolkenfunk.dmg` und `spctl -a -vv /Applications/Wolkenfunk.app`.

## Icons und Screenshots
- **Icons:** `python3 design/icon/build-icons.py` erzeugt alle Icons aus `design/icon/wolkenfunk-symbolic.svg`: Desktop, Tray, Android, iOS und Webseite. Die Ergebnisse sind eingecheckt, der Build braucht kein Werkzeug.
- **Screenshots** für Webseite und Stores entstehen gegen den Demo-Server `core/talk-demo`, mit erfundenen Daten. Siehe `scripts/screenshots/`.
