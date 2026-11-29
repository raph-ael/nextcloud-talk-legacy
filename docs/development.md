# Entwicklung

So ist Wolkenfunk aufgebaut und so baust du die Apps selbst. Wer die App nur nutzen will,
findet die Downloads im [README](../README.md).

## Architektur

Wie bei Signal: ein gemeinsamer **Rust-Kern**, darüber **native UIs** – keine
UI-Kompromisse, Protokoll- und Sync-Logik nur einmal geschrieben.

```
core/            Rust-Workspace
  talk-core/       Login Flow v2, OCS/Talk-API, Sync und Cache, Signaling, Call-Zustandsmaschine, Push
  talk-ffi/        UniFFI → Kotlin (Android) / Swift (iOS)
  talk-node/       napi-rs → Electron (Desktop)
  talk-cli/        Test-CLI gegen einen echten Server
android/         Kotlin + Jetpack Compose
ios/             Swift (SwiftUI + UIKit) – lokal auf einem Mac oder über Codemagic
desktop/         Electron + React + TypeScript
push-proxy/      Push-Proxy (FCM/APNs) für das Nextcloud-Push-v2-Protokoll
design/          Design-Tokens → Kotlin/Swift/CSS
```

Anforderungen an den Server: Nextcloud mit Talk ≥ 23; für Echtzeit-Chat und Anrufe
mit mehreren Teilnehmern der externe Signaling-Server (HPB, `nextcloud-spreed-signaling` ≥ 2.1).

## Kern bauen und testen

Voraussetzungen: Rust (rustup), Node ≥ 24, JDK 21, Android SDK + NDK.

`.env` im Repo-Root (wird nicht eingecheckt):

```
NC_URL=https://cloud.example.org
NC_USER=…             NC_PASS=…           # eigener Account   (-a me)
BOT_A_USER=…          BOT_A_PASS=…        # Test-Account A    (-a a)
BOT_B_USER=…          BOT_B_PASS=…        # Test-Account B    (-a b)
TEST_ROOM_TOKEN=…                          # gemeinsamer Testraum
```

Als Passwort am besten ein App-Passwort verwenden (Einstellungen → Sicherheit).

```sh
cd core
cargo test --workspace
cargo run -p talk-cli -- -a a rooms
cargo run -p talk-cli -- -a a tail <token>          # folgt neuen Nachrichten
cargo run -p talk-cli -- -a b send <token> "Hallo"
cargo run -p talk-cli -- login cloud.example.org    # Login Flow v2 im Browser

# Bindings erzeugen
cargo build -p talk-ffi
cargo run -p talk-ffi --bin uniffi-bindgen -- generate \
  --library target/debug/libtalk_ffi.so --language kotlin --out-dir bindings/kotlin
cargo run -p talk-ffi --bin uniffi-bindgen -- generate \
  --library target/debug/libtalk_ffi.so --language swift --out-dir bindings/swift
```

### Desktop (Electron)

```sh
cd desktop
npm install
npm run core                 # Rust-Kern → native/talk_node.node
npm run dev                  # App mit Hot-Reload
# Entwicklung ohne Login, mit Test-Account aus ../.env:
TALK_DEV_ENV=../.env TALK_DEV_PREFIX=BOT_A npm run dev
npm run dist:linux           # AppImage + .deb
npm run dist:mac             # auf macOS: Universal-dmg/zip (x64 + arm64), ad-hoc signiert
```

Ein selbst gebautes macOS-Paket ist nicht notarisiert: beim ersten Start per Rechtsklick → Öffnen.
Die veröffentlichte `.dmg` ist mit Developer ID signiert und notarisiert, siehe [release.md](release.md), „macOS signieren“.

Unter Ubuntu ≥ 24.04 verweigert Electron im Dev-Modus ggf. den Start
(SUID-Sandbox/AppArmor): dann `npm run dev -- -- --no-sandbox`.

### Android

```sh
cd android
./gradlew :app:assembleRelease   # baut auch den Rust-Kern (cargo-ndk) und die Kotlin-Bindings
adb install -r app/build/outputs/apk/release/app-release.apk
```

Zum Ausprobieren und für Performance-Eindrücke immer den Release-Build nehmen (R8 + Baseline Profiles,
vorerst mit Debug-Schlüssel signiert). Debug-Builds laufen interpretiert und ruckeln beim ersten Scrollen
deutlich (gemessen: ~20 % verpasste Frames statt < 1 %).

Benötigt `cargo install cargo-ndk` und `rustup target add aarch64-linux-android x86_64-linux-android`.

### iOS

Auf einem Mac mit Xcode ≥ 16, Rust (rustup) und [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
cd ios
PROFILE=dev scripts/build-core.sh       # Rust-Kern → Generated/ (Gerät + Simulator, auch Intel)
DEVELOPMENT_TEAM=XXXXXXXXXX xcodegen generate
open TalkLegacy.xcodeproj               # oder:
xcodebuild -scheme TalkLegacy -destination "platform=iOS Simulator,name=iPhone 17" build
```

Das Projekt hat drei Ziele: die App (`TalkApp/`), die Benachrichtigungs-Erweiterung
`TalkNotify` (`NotifyExt/`) und die Teilen-Erweiterung `TalkShare` (`ShareExt/`,
`docs/sharing.md`). Alle drei binden den Kern ein, nur die App WebRTC. Fürs Signieren am Gerät
braucht das Apple-Konto die App-Kennungen `org.wolkenfunk.app`, `.notify` und `.share` und die
App-Gruppe `group.org.wolkenfunk.app` an App und Teilen-Erweiterung; automatisches Signieren mit
`-allowProvisioningUpdates` legt sie beim ersten Gerätebau an. Ein Fork ändert die Kennungen und
die Gruppe in `project.yml` (Berechtigungen und `TalkAppGroup`).

Die Teilen-Erweiterung dekodiert Bilder beim Verkleinern in Software
(`ImagePrep.prepare(url:into:hardware: false, …)`): Mit dem Hardware-Decoder kam
`CGImageSourceCreateThumbnailAtIndex` in der Erweiterung bei großen JPEGs nie zurück (iOS 26,
iPhone 11), das Blatt verschwand ohne Absturzbericht. In Software dauert ein 12-MP-Foto rund
0,1 s. Bitte nicht „aufräumen“. Die App selbst dekodiert weiter in Hardware.

Debug-Builds kennen zwei Umgebungsvariablen für Tests: `TALK_DEV_SERVER`/`TALK_DEV_USER`/
`TALK_DEV_PASS` melden ohne Browser an (dieselben mit `_2` ein zweites Konto, siehe
`docs/accounts.md`), `TALK_FAKE_MIC=<Audiodatei>` ersetzt das Mikrofon. Für Push muss
`TALK_DEV_PASS` ein App-Passwort sein: Mit dem Login-Passwort lehnt Nextcloud die
Push-Registrierung ab, die Anmeldung selbst klappt trotzdem.
Die UI-Tests in `ios/UITests` nutzen sie (an `xcodebuild test` als `TEST_RUNNER_<Name>`).
Für einen Server im eigenen Netz (etwa `talk-demo`) fragt iOS am Gerät nach „lokales Netzwerk“.
Liegt auf dem Gerät ein zweiter Debug-Bau mit demselben Programmnamen (ein Fork, eine alte
Kennung), kann iOS die beiden verwechseln: Der Dialog nennt die andere App, die Freigabe landet
bei ihr, und die App erreicht den Server weiter nicht. Gesehen am iPhone 11; vermutlich, weil
Debug-Bauten mit `ENABLE_DEBUG_DYLIB` als Hauptprogramm denselben Start-Stub haben und iOS die
Freigabe daran festmacht. Abhilfe: die andere App löschen, dann fragt iOS neu. Release-Bauten
betrifft das nicht.

Wer unter Linux entwickelt und auf einem Mac baut: `MAC_HOST=user@mac scripts/mac-sync.sh '<Befehl>'`.

TestFlight-Builds entstehen über Codemagic (`codemagic.yaml`, Tag `ios-v*`).

## Server-Eigenheiten, die man kennen sollte

- **User-Agent und HTTP 426:** Talk akzeptiert Clients mit offiziellem Talk-User-Agent
  nur ab einer Mindestversion und schaltet Features daran frei. Wir melden uns als
  `Nextcloud-Talk v22.0.0` (mobil) bzw. `v1.0.0` (Desktop), siehe `TALK_COMPAT_*` in
  `core/talk-core/src/client.rs`. Auf Mobilgeräten ist der Talk-User-Agent nötig,
  damit Talk-Pushes an das Gerät gehen. Werden auf dem Server Ende-zu-Ende-verschlüsselte
  Anrufe aktiviert, steigt die Mindestversion – dann muss das Feature hier mit rein.
- Leere Objekte kommen als `[]` (PHP) – siehe tolerante Deserializer in `models.rs`.
- Ein Cookie-Jar pro Account: Talk bindet Raum-Sessions an die PHP-Session.
- Push: Der offizielle Nextcloud-Push-Proxy funktioniert nur mit den offiziellen Apps;
  eigene Builds brauchen einen eigenen Proxy (`push-proxy/`).
