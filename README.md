<div align="center">

<img src="website/public/icon-192.png" width="96" height="96" alt="">

# Wolkenfunk

<p>
  <b>Schnelle, native Apps für <a href="https://nextcloud.com/talk/">Nextcloud Talk</a></b><br>
  für Windows, macOS, Linux, Android und iOS
</p>

<p>
  <a href="#herunterladen">Herunterladen</a> ·
  <a href="#funktionen">Funktionen</a> ·
  <a href="#was-du-brauchst">Voraussetzungen</a> ·
  <a href="https://wolkenfunk.org">Webseite</a> ·
  <a href="#für-entwickler">Für Entwickler</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="website/public/screenshots/desktop-ungelesen-dunkel.webp">
  <img src="website/public/screenshots/desktop-ungelesen-hell.webp" width="820" alt="Wolkenfunk am Computer: links die Chatliste mit der Ordnerleiste, rechts ein Gruppenchat mit Ungelesen-Linie">
</picture>

</div>

Wolkenfunk macht aus deiner eigenen Nextcloud einen Messenger für Computer und Handy.
Chats öffnen sofort, auch ohne Netz, und ein Anruf klingelt wie ein Telefonat.
Die App spricht nur mit deinem Server: kein zusätzliches Konto, kein Tracking.

<sub>*Wolkenfunk is a fast, native client for Nextcloud Talk. This README and the app are in German for now.*</sub>

## Herunterladen

| System | Download | Läuft auf | Updates |
|---|---|---|---|
| **Windows** | [Wolkenfunk-Setup.exe](https://pkg.wolkenfunk.org/windows/Wolkenfunk-Setup.exe) | Windows 10 und 11, 64-Bit | automatisch |
| **macOS** | [Wolkenfunk.dmg](https://pkg.wolkenfunk.org/mac/Wolkenfunk.dmg) | macOS 12 oder neuer, Intel und Apple Silicon | automatisch |
| **Debian, Ubuntu** | [wolkenfunk_amd64.deb](https://pkg.wolkenfunk.org/apt/wolkenfunk_amd64.deb) | ab Debian 12 und Ubuntu 22.04, x86_64 | mit den Systemupdates |
| **Linux allgemein** | [Wolkenfunk-x86_64.AppImage](https://pkg.wolkenfunk.org/appimage/Wolkenfunk-x86_64.AppImage) | alle Distributionen, x86_64 | automatisch |
| **Linux (Flatpak)** | [wolkenfunk.flatpakref](https://pkg.wolkenfunk.org/flatpak/wolkenfunk.flatpakref) | alle Distributionen mit Flatpak, x86_64 | über Flatpak (`flatpak update`) |
| **Android** | [wolkenfunk.apk](https://pkg.wolkenfunk.org/android/wolkenfunk.apk) | Android 8 oder neuer | von Hand: neue APK darüber installieren |
| **iOS** | [App Store](https://apps.apple.com/de/app/wolkenfunk/id6834745289) | iPhone, iOS 17 oder neuer | über den App Store |

Die Links zeigen immer auf die neueste Version. Das Flatpak kommt aus unserer eigenen Paketquelle, nicht von Flathub (`flatpak install https://pkg.wolkenfunk.org/flatpak/wolkenfunk.flatpakref`).

Wolkenfunk ist noch in Entwicklung, das hier sind frühe Testversionen. Die Pakete für Windows und
macOS sind signiert. Windows kann trotzdem nachfragen, solange die Signatur neu ist:

<details>
<summary><b>Windows</b></summary>

Die Installation braucht keine Administratorrechte. Das Installationsprogramm ist signiert.
Solange die Signatur neu ist, kann Windows trotzdem „Der Computer wurde durch Windows geschützt“
zeigen, dann mit dem Namen des Herausgebers.
Klicke in dem Fall auf „Weitere Informationen“ und dann auf „Trotzdem ausführen“.

Prüfsummen: [SHA256SUMS](https://pkg.wolkenfunk.org/windows/SHA256SUMS)
</details>

<details>
<summary><b>macOS</b></summary>

Öffne die `.dmg` und ziehe Wolkenfunk in den Ordner „Programme“. Die App ist signiert und von Apple
auf Schadsoftware geprüft. Beim ersten Öffnen fragt macOS einmal, ob du die aus dem Internet
geladene App öffnen möchtest. Danach aktualisiert sich Wolkenfunk selbst.

Hast du Wolkenfunk vor dem 28. November 2026 geladen? Diese Versionen aktualisieren sich noch
nicht selbst: Lade die `.dmg` einmal neu und ersetze die App im Ordner „Programme“.

Prüfsummen: [SHA256SUMS](https://pkg.wolkenfunk.org/mac/SHA256SUMS)
</details>

<details>
<summary><b>Debian und Ubuntu</b></summary>

Das Paket richtet beim Installieren die Wolkenfunk-Paketquelle ein. Updates kommen danach mit den
normalen Systemupdates.

```sh
sudo apt install ./wolkenfunk_amd64.deb
```

Oder nur die Paketquelle einrichten und dann installieren:

```sh
sudo curl -fsSLo /etc/apt/sources.list.d/wolkenfunk.sources \
  https://pkg.wolkenfunk.org/apt/wolkenfunk.sources
sudo apt update && sudo apt install wolkenfunk
```

Die Pakete sind signiert mit dem Schlüssel `F980 BE28 D9EA 63A0 7A86 6E13 3641 FF50 244C 4126`
([öffentlicher Schlüssel](https://pkg.wolkenfunk.org/apt/wolkenfunk.asc)).

Prüfsummen: [SHA256SUMS](https://pkg.wolkenfunk.org/apt/SHA256SUMS)
</details>

<details>
<summary><b>AppImage</b></summary>

Eine Datei für alle Distributionen, ohne Installation und ohne Administratorrechte.

```sh
chmod +x Wolkenfunk-x86_64.AppImage
./Wolkenfunk-x86_64.AppImage
```

Prüfsummen: [SHA256SUMS](https://pkg.wolkenfunk.org/appimage/SHA256SUMS)
</details>

<details>
<summary><b>Android</b></summary>

Beim Öffnen der APK fragt Android, ob dein Browser oder Dateimanager Apps installieren darf:
Erlaube das unter „Aus dieser Quelle zulassen“. Warnt Google Play Protect vor einer unbekannten App,
wähle „Trotzdem installieren“.

Für eine neue Version lädst du die APK erneut und installierst sie über die alte. Konto und Chats
bleiben erhalten. Kleinere Varianten für nur einen Prozessortyp liegen im
[Download-Ordner](https://pkg.wolkenfunk.org/android/).

Die APK ist signiert mit dem Zertifikat (SHA-256)
`FC:2D:D9:F9:C5:92:4D:A3:73:40:8E:DD:31:00:12:65:4F:2D:D0:47:F6:C6:77:B8:A8:F0:E8:A6:09:BC:42:99`.
Prüfen kannst du das mit `apksigner verify --print-certs wolkenfunk.apk` oder auf dem Handy mit der
App AppVerifier.

Prüfsummen: [SHA256SUMS](https://pkg.wolkenfunk.org/android/SHA256SUMS)
</details>

## So sieht es aus

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="website/public/screenshots/android-chats-dunkel.webp">
    <img src="website/public/screenshots/android-chats-hell.webp" width="250" alt="Android: Chatliste mit der Ordnerleiste darüber: Alle Chats, Direktchats, Gruppen">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="website/public/screenshots/android-ungelesen-dunkel.webp">
    <img src="website/public/screenshots/android-ungelesen-hell.webp" width="250" alt="Android: Gruppenchat mit Ungelesen-Linie und Bild">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="website/public/screenshots/ios-sprachnachricht-dunkel.webp">
    <img src="website/public/screenshots/ios-sprachnachricht-hell.webp" width="250" alt="iPhone: Chat mit einer Sprachnachricht">
  </picture>
</p>

<p align="center"><sub>Chatliste und Gruppenchat auf Android, Sprachnachricht auf dem iPhone.</sub></p>

## Funktionen

- **Chats in Ordnern.** Über der Chatliste steht eine Leiste mit Ordnern, jeder mit einem Zähler
  für Ungelesenes: „Alle Chats“, „Direktchats“, „Gruppen“ und eigene Ordner wie „Familie &
  Freunde“ oder „Arbeit“. Favoriten stehen in jedem Ordner oben. Eigene Ordner liegen auf dem
  Server und sind auf allen Geräten gleich; im Browser erscheinen sie als Kategorien.
- **Weiterlesen, wo du aufgehört hast.** Ein Chat öffnet sich an der Linie „5 ungelesene
  Nachrichten“. Trenner mit „Heute“, „Gestern“ oder dem Datum gliedern den Verlauf.
- **Sprachnachrichten, Bilder und Anhänge.** Dazu Antworten auf einzelne Nachrichten, Reaktionen
  und Lesebestätigungen.
- **Nachrichten bearbeiten und löschen.** Eigene Nachrichten änderst du noch 24 Stunden lang,
  löschen kannst du sie jederzeit. Beides gilt für alle im Chat.
- **Anrufe mit Ton und Video,** zu zweit oder in der Gruppe. Am Computer teilst du auch deinen
  Bildschirm.
- **Benachrichtigungen, die ankommen.** Auf Android melden sich Nachrichten und Anrufe auch bei
  beendeter App. Du antwortest direkt aus der Benachrichtigung oder markierst den Chat als gelesen.
  „Nicht stören“ stellst du mit Dauer oder nach deiner Arbeitszeit ein, es gilt auf allen Geräten.
- **Sehen, wer da ist.** Ein Punkt am Avatar zeigt, wer online, abwesend oder beschäftigt ist. Dazu
  kommen Statusmeldungen wie „🏡 Homeoffice“. Wer das nicht möchte, zeigt sich als offline.
- **Medienübersicht je Chat:** Bilder, Dateien, Aufnahmen und Links an einem Ort.
- **Mehrere Konten.** Du bist mit mehreren Nextclouds gleichzeitig angemeldet und wechselst über
  deinen Avatar. Eine Zahl daran zeigt, wo Neues wartet, und Anrufe klingeln in jedem Konto.
- **Offline nutzbar.** Chats liegen auf dem Gerät. Was du ohne Netz schreibst, geht raus, sobald
  die Verbindung wieder steht.
- **Hell, dunkel und deine Akzentfarbe.**
- **Open Source,** unter AGPL-3.0.

Mehr dazu mit Bildern auf [wolkenfunk.org/funktionen](https://wolkenfunk.org/funktionen/).

## Was du brauchst

- **Ein Konto auf einer Nextcloud mit Talk.** Wolkenfunk braucht Talk 23 oder neuer, das gehört zu
  Nextcloud 33. Eigene Ordner gibt es ab Talk 24.
- **Für Anrufe das „High-Performance-Backend“** von Talk auf dem Server. Ohne gibt es in
  Wolkenfunk den Chat, aber keine Anrufe. Ob es eingerichtet ist, weiß die Person, die deine
  Nextcloud betreibt.

Und so geht es los:

1. Wolkenfunk installieren und öffnen.
2. Die Adresse deiner Nextcloud eingeben, zum Beispiel `cloud.example.org`.
3. Im Browser anmelden und den Zugriff erlauben. Danach erscheinen deine Chats.

## Was noch fehlt

- **Am Computer** kommen Benachrichtigungen nur, solange Wolkenfunk läuft. Die App bleibt dafür im
  Tray, und in den Einstellungen gibt es „Beim Anmelden starten“.
- **Ende-zu-Ende-verschlüsselte Anrufe** kann Wolkenfunk noch nicht.
- **Sprache:** Die Oberfläche ist bisher nur deutsch.

Fehler und Wünsche nimmt die [Issue-Liste](https://github.com/raph-ael/nextcloud-talk-legacy/issues) entgegen.

## Für Entwickler

Ein gemeinsamer Kern in Rust enthält Protokoll, Sync, Cache und Anruflogik. Darüber liegt für jedes
System eine eigene Oberfläche: Kotlin mit Jetpack Compose auf Android, Swift auf iOS, Electron mit
React am Computer.

```
core/          Rust-Kern mit Bindings für Kotlin, Swift und Node
android/       Kotlin + Jetpack Compose
ios/           Swift (SwiftUI + UIKit)
desktop/       Electron + React + TypeScript
push-proxy/    Push-Proxy (FCM/APNs) für das Nextcloud-Push-Protokoll
design/        Icon und Design-Tokens
website/       wolkenfunk.org
```

- [Bauen und entwickeln](docs/development.md): Voraussetzungen, Befehle je Plattform, Eigenheiten des Servers
- [Releases](docs/release.md): Kanäle, Updates und der Weg zu einer neuen Version
- Wie sich die Apps verhalten:
  [Chat](docs/chat.md) ·
  [Anhänge](docs/attachments.md) ·
  [Teilen](docs/sharing.md) ·
  [Anrufe](docs/calls.md) ·
  [Transkripte](docs/transcripts.md) ·
  [Medienübersicht](docs/media.md) ·
  [Benachrichtigungen](docs/notifications.md) ·
  [Status](docs/status.md) ·
  [Verbindungsanzeige](docs/connection.md) ·
  [Mehrere Konten](docs/accounts.md) ·
  [Chat-Ordner](docs/folders.md) ·
  [Gruppen](docs/groups.md) ·
  [Einstellungen](docs/settings.md)

## Lizenz und Dank

Wolkenfunk steht unter der [AGPL-3.0](LICENSE). Es ist ein unabhängiges Projekt und nicht mit der
Nextcloud GmbH verbunden.

Die Bedienkonzepte orientieren sich an den [Signal-Apps](https://github.com/signalapp).
Es wird kein Signal-Code übernommen.
