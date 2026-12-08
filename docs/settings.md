# Einstellungen, Darstellung und Chat-Menü

Die App bekommt einen eigenen Bereich „Einstellungen“ mit Unterseiten, ähnlich wie Signal; übernommen wird nur das Muster, keine Texte oder Farben.

Darin liegt „Darstellung“ mit Design und Akzentfarbe. Dazu kommt ein Menü an jedem Chat in der Liste: am Desktop per Rechtsklick, auf Android und iOS per langem Drücken.

## Einstieg

- Ein Klick oder Tippen auf den **eigenen Avatar** oben links in der Chatliste öffnet die Einstellungen direkt. Das gilt auf allen Plattformen. Ab zwei Konten öffnet er stattdessen das Kontomenü, das auch zu den Einstellungen führt (`docs/accounts.md`).
- **Desktop:**
  - Oben in der Chatliste steht ein Zahnrad mit dem Label „Einstellungen“. Es öffnet die Einstellungen direkt. Ein „⋯“-Menü gibt es nicht mehr.
  - Der Kurzbefehl ist Strg+, bzw. ⌘,.
  - Auf macOS steht im App-Menü unter „Über Wolkenfunk“ der Eintrag „Einstellungen …“ (⌘,).
- **Android:** Das Menü oben rechts enthält nur noch „Einstellungen“.
- **iOS:** Das bisherige Avatar-Menü wird ein Knopf, der die Einstellungen öffnet (Label „Einstellungen“).

## Aufbau

### Startseite „Einstellungen“

1. **Kopf:**
   - Avatar 64, darunter der Name.
   - Darunter gedämpft der Server ohne `https://`.
   - Bearbeiten lässt sich dort nichts.
2. **Zeilen** (Symbol links in `muted`, Titel, Pfeil rechts):
   | Zeile | Plattform | Symbol |
   |---|---|---|
   | Status (`docs/status.md`) | alle, wenn der Server einen Status kennt | Smiley, rechts die Meldung |
   | Nicht stören (`docs/do-not-disturb.md`) | alle, wenn der Server einen Status kennt | Mond, rechts der Stand |
   | Allgemein | nur Desktop | Zahnrad |
   | Darstellung | alle | Pinsel bzw. Palette |
   | Audio und Video | nur Desktop | Mikrofon |
   | Benachrichtigungen | alle | Glocke |
   | Chat-Ordner | alle | Sprechblase |
   | Über Wolkenfunk | alle | Info-Kreis |
3. **Ganz unten** steht **„Abmelden“** in `danger`. Es meldet das aktive Konto ab und fragt auf allen Plattformen nach; Text und Ablauf stehen in `docs/accounts.md`.

Unter dem Kopf steht der Abschnitt „Konten“ mit den anderen Konten und „Konto hinzufügen“ (`docs/accounts.md`).

### „Allgemein“ (Desktop)

- Ein Schalter **„Beim Schließen im Hintergrund weiterlaufen“** mit dem Untertitel „Damit Anrufe und Nachrichten ankommen“.
- Er gilt nur unter Linux und Windows. Auf macOS zeigt die Seite nur „Beim Anmelden starten“.
- Ein zweiter Schalter **„Beim Anmelden starten“**, standardmäßig aus (`docs/notifications.md`, „Desktop“). Im Flatpak fehlt er.
- Dahinter steht dieselbe Einstellung wie das Häkchen im Tray-Menü (`settings.closeToTray`). Beide zeigen immer denselben Stand.

### „Darstellung“ (alle)

1. **Vorschau** oben:
   - Eine fremde Blase „Wie gefällt dir die neue Farbe?“ und eine eigene Blase „Sieht gut aus!“.
   - Beide nutzen die echten Blasen-Stile, die eigene in der gewählten Farbe.
2. **„Design“** ist eine Auswahl mit drei Werten:
   - „System“ (Standard)
   - „Hell“
   - „Dunkel“
3. **„Akzentfarbe“** ist ein Raster runder Farbfelder, 40–44 groß und in mindestens 5 Spalten:
   - Jedes Feld zeigt den Akzent des aktuellen Modus.
   - Das gewählte Feld hat ein weißes Häkchen und einen Ring.
   - Das Label ist der Farbname, beim gewählten Feld mit „, ausgewählt“.
4. **„Ansicht“** (nur Desktop) ist eine Auswahl wie „Design“, mit zwei Werten:
   - „Sprechblasen“ (Standard)
   - „Kompakt“ mit dem Untertitel „Einzeilige Chatliste, Nachrichten untereinander“

   Was sich ändert, steht in `docs/compact-view.md`. Die Vorschau oben zeigt die gewählte Ansicht.
5. **„Chatliste“** (alle) ist ein Abschnitt:
   - Am Handy steht hier die Zeile **„Chat-Ordner“** mit Chevron; sie öffnet die Seite „Chat-Ordner“ (`docs/folders.md`). Am Desktop steht „Chat-Ordner“ in der Navigation der Einstellungen.
   - Den Schalter „Gruppen und Direktchats trennen“ gibt es nicht mehr. Dafür gibt es die Ordner „Direktchats“ und „Gruppen“.
   - Darunter die Auswahl **„Sortierung“** mit „Letzte Aktivität“ (Standard) und „Name (A–Z)“. Sie gilt für das aktive Konto und liegt auf dem Server (`docs/folders.md`, „Sortierung“). Schlägt das Speichern fehl, springt die Auswahl zurück, und der Fehlertext kommt als Toast.
6. **Jede Änderung gilt sofort** in der ganzen App, auch in offenen Sheets und Dialogen. Einen Knopf „Speichern“ gibt es nicht.

**Was die Akzentfarbe färbt:**
- alles, was heute `accent` nutzt: Knöpfe, Links, Schalter, Häkchen, Badges, Auswahl, „Neue Gruppe“-Kreise
- die eigene Blase (`bubble`)

**Was gleich bleibt:**
- `danger`
- der grüne Anruf-Punkt
- das Anruf-Fenster, das immer dunkel ist
- das App-Icon

### „Audio und Video“ (Desktop)

Hier wählt und testet man Mikrofon, Lautsprecher und Kamera. Dieselbe Wahl steht im Anruf an den Pfeilen neben „Stumm“ und „Kamera“ (`docs/calls.md`, „Desktop-Geräte wie bei Meet“). Beide Stellen zeigen immer denselben Stand.

| Abschnitt | Untertitel | Auswahl | Test |
|---|---|---|---|
| **„Mikrofon“** | „Für Anrufe und Sprachnachrichten“ | „Systemstandard“, darunter die Mikrofone | Knopf „Mikrofon testen“ |
| **„Lautsprecher“** | „Für Anrufe und Klingeltöne“ | „Systemstandard“, darunter die Lautsprecher | Knopf „Testton abspielen“ |
| **„Kamera“** | keiner | „Systemstandard“, darunter die Kameras | Knopf „Vorschau anzeigen“ |

**Auswahl:**
- Eine Radioliste wie „Design“. „Systemstandard“ ist die Vorgabe.
- Ein Gerät ohne Namen heißt „Gerät n“. Lange Namen werden gekürzt, nie umbrochen.
- Jede Auswahl gilt sofort und bleibt gespeichert. Im laufenden Anruf wechselt sie das Gerät sofort.
- Steckt man ein Gerät an oder ab, aktualisieren sich die Listen von selbst.

**Kein Gerät geht von allein an.** Das Öffnen der Seite schaltet weder Mikrofon noch Kamera ein. Verlässt man die Seite oder die Einstellungen, gehen beide wieder aus.

**„Mikrofon testen“:**
- Der Knopf öffnet das gewählte Mikrofon. An seiner Stelle erscheinen der Pegelbalken, darunter gedämpft „Sprich etwas, der Balken zeigt deinen Pegel.“ und der Knopf „Test beenden“.
- Wählt man währenddessen ein anderes Mikrofon, läuft der Test mit dem neuen weiter.
- Im laufenden Anruf gibt es keinen Knopf: Der Balken zeigt sofort das Mikrofon des Anrufs. Stummgeschaltet bleibt er leer, der Satz darunter lautet dann „Stummgeschaltet“.
- Beginnt ein Anruf während des Tests, endet der Test, und der Balken zeigt das Mikrofon des Anrufs.

**„Testton abspielen“** spielt den kurzen Ton aus dem Anruf auf dem gewählten Lautsprecher. Das gilt auch direkt nach dem Start der App: Der gewählte Lautsprecher wird beim Start aufgelöst, nicht erst beim ersten Anruf.

**„Vorschau anzeigen“:**
- Der Knopf öffnet die gewählte Kamera. An seiner Stelle erscheinen das gespiegelte Bild (16:9, höchstens 320 breit) und der Knopf „Vorschau beenden“.
- Wählt man währenddessen eine andere Kamera, wechselt das Bild.
- Ist im laufenden Anruf die eigene Kamera an, zeigt die Seite ohne Knopf das laufende Bild.

**Fehler** stehen als Text unter dem Knopf, mit den Sätzen aus dem Anruf („Kein Zugriff auf das Mikrofon“, „Kein Mikrofon gefunden“, „Das Mikrofon wird von einer anderen App benutzt“, ebenso für die Kamera). Der Knopf bleibt für einen neuen Versuch.

**macOS:** Vor „Mikrofon testen“ und „Vorschau anzeigen“ läuft die Abfrage der Systemfreigabe wie vor einem Anruf, bei Ablehnung mit dem Hinweis auf die Systemeinstellungen (Text beim Mikrofon: „Für den Test braucht Wolkenfunk das Mikrofon. …“).

### „Benachrichtigungen“ (Desktop)

Ein Abschnitt **„Nachrichtenton“**, eine Radioliste wie „Design“. Ein Klick wählt den Ton, gilt sofort und spielt ihn einmal vor.

| Wahl | Untertitel | Was klingt |
|---|---|---|
| **„Systemton“** (Vorgabe) | Linux: „Aus dem Klangschema des Systems“, ohne Datei „Spielt das System, falls eingestellt“; sonst „Spielt das System“ | Windows und macOS: das System, die Benachrichtigung ist nicht stumm. Linux: die App selbst, mit der Datei des Klangschemas (unten). Ohne Datei bleibt es beim Benachrichtigungsdienst. |
| **„Tropfen“**, **„Pling“**, **„Glöckchen“**, **„Klopfen“** | keiner | eigene Töne der App, mit WebAudio erzeugt wie die Anruftöne (`call/tones.ts`), leiser als der Klingelton; die Benachrichtigung ist stumm (Windows, macOS) |
| **„Kein Ton“** | keiner | nichts von der App, die Benachrichtigung ist stumm (Windows, macOS) |

Darunter in `muted`: „Für einzelne Chats: Rechtsklick auf den Chat in der Liste.“

**Wann der Ton kommt:**
- Er gehört zu den Nachrichtenbenachrichtigungen, einzeln und gesammelt („Neue Nachrichten in {n} Chats“). Wo keine Benachrichtigung erscheint, gibt es auch keinen Ton (`docs/notifications.md`). Verpasste Anrufe und andere Meldungen behalten den Systemton.
- Höchstens ein Ton in 2 Sekunden.
- Während eines Anrufs, auch eines klingelnden, gibt es keinen Ton, und die Benachrichtigung ist stumm.
- Die App spielt ihn auf dem gewählten Lautsprecher („Audio und Video“), auch bei verstecktem Fenster.
- **Linux:** Electron kann dort eine Benachrichtigung nicht stumm schalten (es setzt den Hinweis `suppress-sound` nicht, Stand Electron 45). Ob der Benachrichtigungsdienst selbst einen Ton spielt, entscheidet er. COSMIC und GNOME spielen ohne Ton-Hinweis nichts. KDE spielt den Ton, der dort für die App eingestellt ist; dann klingt es doppelt, bis man eine der beiden Seiten abschaltet.

**Klangschema unter Linux** (freedesktop Sound Theme Specification):
- Den Namen liest die App aus `gsettings get org.gnome.desktop.sound theme-name`. Gibt es keinen, nimmt sie `[Sounds] Theme` aus `kdeglobals`, sonst `freedesktop`.
- Steht `event-sounds` auf `false`, gibt es keine Datei.
- Gesucht wird in `$XDG_DATA_HOME/sounds` und in `sounds` unter jedem Ordner aus `$XDG_DATA_DIRS`:
  - im Schema in `stereo` und den Ordnern aus `Directories` in `index.theme` (Kommas oder Leerzeichen als Trenner), dann in den Schemata aus `Inherits`, zuletzt in `freedesktop`;
  - die Namen `message-new-instant`, `message-new`, `message` in dieser Reihenfolge, je mit `.oga`, `.ogg` oder `.wav`.
- Die Seite sucht beim Öffnen neu, ein geändertes Schema gilt also ab dann.
- Im Flatpak sieht die App die Klänge des Systems nicht. Dort gilt dann „ohne Datei“.

### „Benachrichtigungen“ (Android und iOS)

- Eine Zeile **„Systemeinstellungen öffnen“**:
  - Android: `Settings.ACTION_APP_NOTIFICATION_SETTINGS`
  - iOS: `UIApplication.openNotificationSettingsURLString`
- Darunter ein Hinweis in `muted`: „Für einzelne Chats: Chat in der Liste lange gedrückt halten.“

### „Chat-Ordner“

- Die Zeile öffnet die Seite „Chat-Ordner“ direkt (docs/folders.md). Eine Zwischenseite gibt es nicht.

### „Über Wolkenfunk“ (alle)

- **App-Icon** 64 und „Wolkenfunk“.
- Darunter „Version X.Y.Z“ und gedämpft „Kern X.Y.Z“.
- **„Nach Updates suchen“** gibt es nur im AppImage, unter Windows und in der signierten Mac-App (wo `update.ts` aktiv ist):
  - Während der Suche steht dort „Suche …“.
  - Danach „Wolkenfunk ist aktuell“ oder der vorhandene Ablauf „Update bereit“.
- **Links**, die im Browser öffnen:
  - „Webseite“ → `https://wolkenfunk.org`
  - „Quellcode“ → `https://github.com/raph-ael/nextcloud-talk-legacy`
- **„Lizenz: AGPL-3.0“** als Text.

## Layout je Plattform

- **Desktop:**
  - Die Einstellungen ersetzen das ganze Fenster und bestehen aus zwei Spalten.
  - **Links**, in der Breite der Chatliste:
    - der Kopf mit dem Zurück-Pfeil „Zurück zu den Chats“ und dem Titel „Einstellungen“,
    - darunter Profil und Zeilen.
    - Die gewählte Zeile ist hervorgehoben wie ein aktiver Chat.
  - **Rechts** steht die Unterseite mit dem Seitentitel oben. Beim Öffnen ist „Darstellung“ gewählt.
  - Esc oder der Pfeil führen zurück zu den Chats. Ein offener Chat bleibt mit Entwurf und Scrollposition darunter erhalten. Ein laufender Anruf ist davon nicht betroffen.
- **Android:**
  - Ein eigener Bildschirm als Overlay, gleitet von rechts herein wie `GroupInfoScreen`.
  - Unterseiten gleiten innerhalb davon herein. Die Zurück-Taste geht eine Ebene zurück.
- **iOS:** Push in den bestehenden `NavigationStack`, mit Routen für die Startseite und je Unterseite, in einer gruppierten Liste.

## Einrichtung beim ersten Start (Desktop)

Wer Wolkenfunk am Desktop zum ersten Mal startet, wählt vor der Anmeldung die Ansicht. Mehr fragt die Einrichtung nicht. Android und iOS zeigen wie bisher gleich die Anmeldung.

### Wann sie erscheint

- Nur wenn **kein Konto** angemeldet ist **und** die Einrichtung auf diesem Gerät noch nicht erledigt ist (`setupDone` fehlt oder ist `false`).
- Erledigt ist sie mit „Weiter“ in Schritt 1 oder sobald ein Konto angemeldet ist, auch bei einem Entwicklungsstart mit `TALK_DEV_*`.
- Gibt es beim Start schon ein Konto, gilt sie als erledigt. Wer Wolkenfunk schon nutzt, sieht sie nach einem Update nie.
- Danach kommt sie nicht wieder, auch nicht nach dem Abmelden des letzten Kontos. Dann erscheint die Anmeldung allein.
- Wird die App in Schritt 1 beendet, erscheint die Einrichtung beim nächsten Start wieder. Was bis dahin gewählt wurde, bleibt.
- „Konto hinzufügen“ zeigt sie nie.

### Gemeinsames

- Jeder Schritt ist eine Karte in der Mitte des Fensters, wie die Anmeldung. Die Karte von Schritt 1 ist 420 breit, höchstens 92 % der Fensterbreite.
- Die Auswahl gilt sofort und wird gespeichert wie in „Darstellung“. Die Vorgabe ist Sprechblasen.
- Akzentfarbe und Design (System, Hell, Dunkel) fragt die Einrichtung nicht ab. Es gelten Blau und das Design des Systems, beides lässt sich in „Darstellung“ ändern.
- Enter drückt „Weiter“, solange kein anderer Knopf den Fokus hat. Beim Öffnen hat „Weiter“ den Fokus.
- Ist das Fenster niedriger als die Karte, scrollt der Bildschirm. Nichts wird abgeschnitten, auch nicht im kleinsten Fenster (380 × 480).

### Schritt 1: Ansicht

Von oben nach unten:

1. Das App-Icon in 64 und der Titel **„Willkommen bei Wolkenfunk“**.
2. Gedämpft: „Wie sollen deine Chats aussehen?“
3. Zwei **Bildkarten** nebeneinander, gleich breit, mit 12 Abstand: links „Sprechblasen“, rechts „Kompakt“. Jede zeigt oben ein schematisches Bild und darunter ihren Namen.
4. Der Knopf **„Weiter“** in der Akzentfarbe.
5. Gedämpft und klein: „Das kannst du später in den Einstellungen ändern.“

**Die Bildkarten:**
- Beide zusammen sind die Radiogruppe „Ansicht“, jede Karte ist als Ganzes ein Knopf.
- Die gewählte Karte hat einen 2 starken Rand in der Akzentfarbe und eine blasse Fläche in der Akzentfarbe (12 %). Die andere hat den normalen Rand, 1 stark, und keine Fläche. Die Karte ändert ihre Größe beim Wählen nicht.
- Der Name steht mittig unter dem Bild, in der gewählten Karte halbfett.

**Die Bilder** sind gezeichnet (SVG), ohne Schrift und ohne echte Inhalte. Sie zeigen ein kleines Fenster mit Chatliste links (etwa ein Drittel) und Chat rechts, getrennt durch eine feine Linie. Alle Flächen kommen aus den Farben der App, sodass die Bilder dem Design und der Akzentfarbe folgen:

| | „Sprechblasen“ | „Kompakt“ |
|---|---|---|
| Chatliste | drei Zeilen: ein Kreis, daneben zwei Balken übereinander (Name und Vorschau) | fünf Zeilen: ein kleiner Kreis und ein Balken in einer Zeile |
| Chat | drei Blasen mit runden Ecken: links eine graue, rechts eine in der Akzentfarbe, links wieder eine graue, unterschiedlich breit | drei Nachrichten untereinander, alle linksbündig: ein kleiner Kreis, daneben ein kurzer kräftigerer Balken (Name) und darunter ein langer Balken (Text); keine Blasen, keine Akzentfläche |

- Graue Flächen nutzen die Füllfarbe der fremden Blase, Balken die gedämpfte Textfarbe mit geringer Deckkraft, die eigene Blase `--bubble-own`.
- Die Bilder sind für die Bedienhilfe ausgeblendet. Die Bezeichnung der Karte ist ihr Name.

### Schritt 2: Anmelden

- Die Anmeldekarte wie bisher, mit dem Titel „Anmelden“ statt „Willkommen“.
- Unter „Anmelden“ steht der Knopf **„Zurück“** (wie „Abbrechen“ bei „Konto hinzufügen“). Er führt zu Schritt 1, die Auswahl steht noch da. Während auf die Bestätigung im Browser gewartet wird, fehlt er.
- Esc führt ebenfalls zurück, außer während des Wartens.

### Schrittanzeige

Unter der Karte stehen in beiden Schritten zwei Punkte (8 groß, Abstand 8): der aktuelle in der Akzentfarbe, der andere gedämpft (die gedämpfte Textfarbe mit 45 % Deckkraft). Sie sind nicht bedienbar und tragen zusammen die Bezeichnung „Schritt 1 von 2“ bzw. „Schritt 2 von 2“.

## Speicherung

Die Einstellungen gelten nur für das Gerät. Sie gehören nicht zum Konto und bleiben beim Abmelden erhalten.

Die Ausnahme ist die „Sortierung“: Sie gehört zum Konto und liegt auf dem Server (`docs/folders.md`, „Sortierung“). Die Plattform speichert dafür nichts selbst und liest den Wert über `sortOrder()` vom Kern.

| Plattform | Ort | Schlüssel |
|---|---|---|
| Desktop | `settings.json` im Datenordner (Main-Prozess) | `theme`: `system`, `light` oder `dark`; `accent`: Farb-id; `layout`: `bubbles` oder `compact`; `setupDone`: `true`, sobald die Einrichtung erledigt ist; `messageSound`: `system`, `tropfen`, `pling`, `gloeckchen`, `klopfen` oder `none` |
| Android | SharedPreferences `ui` | `theme`, `accent` |
| iOS | UserDefaults | `appearance.theme`, `appearance.accent` |

Fehlt der Wert oder ist er unbekannt, gelten `system`, `blau`, `bubbles`, `true` bzw. `system`.

**Gerätewahl am Desktop:** Mikrofon, Lautsprecher und Kamera liegen nicht in `settings.json`, sondern im Speicher des Fensters (`localStorage`), unter `callMicrophone`, `callSpeaker` und `callCamera`. Der Wert ist die Gerätekennung, ohne Eintrag gilt der Systemstandard. Die Kennungen gehören zu diesem Speicher und wären ohne ihn wertlos.

**Desktop:**
- Die IPC-Aufrufe sind:
  - `appearance()` mit `{theme, accent, layout}`
  - `setAppearance(theme, accent)`
  - `setLayout(layout)`
  - `setupDone()` mit `true` oder `false` und `finishSetup()` für die Einrichtung beim ersten Start
  - `ensureMedia(kind)` mit `microphone` oder `camera` für die Systemfreigabe vor einem Test; außerhalb von macOS immer `true`
  - `messageSound()` und `setMessageSound(sound)`; `systemSound()` liefert unter Linux die Datei des Klangschemas als Bytes, sonst `null`
- Ist ein Nachrichtenton fällig, meldet der Main-Prozess `messageSound` mit dem Ton; das Fenster spielt ihn.
- Jede Änderung der Darstellung meldet das Ereignis `appearanceChanged`.
- Der Renderer setzt `data-layout` auf `<html>`.

## Akzentfarben

**Quelle:** `design/theme/accents.json`. Nach jeder Änderung läuft `python3 design/theme/build-theme.py`. Das Skript:
- prüft den Kontrast:
  - weiße Schrift auf der eigenen Blase, dem hellen Akzent und Hover: mindestens 4,5:1,
  - dunkler Akzent: mindestens 4:1, sowohl mit weißer Schrift als auch auf #121212,
- schreibt die eingecheckten Tabellen:
  - `desktop/src/renderer/src/accents.ts`
  - `android/…/ui/Accents.kt`
  - `ios/TalkApp/UI/Accents.swift`

Diese Dateien werden nie von Hand geändert.

**Jeder Eintrag** hat:
- `id` und `name`
- je Modus (`light`/`dark`): `accent`, `hover` und `bubble`. Die Blase ist in beiden Modi dieselbe, damit weiße Schrift gut lesbar bleibt.

**Reihenfolge im Raster:** Blau (Standard), Indigo, Violett, Pink, Rot, Orange, Bernstein, Grün, Petrol, Schiefergrau.

**Umsetzung:**
- **Desktop:**
  - Der Main-Prozess setzt `nativeTheme.themeSource`. Damit folgen `prefers-color-scheme` im CSS, der Fensterhintergrund, das Tray-Symbol und die Avatare.
  - Der Renderer setzt `--accent`, `--accent-hover` und `--bubble-own` auf `:root`, passend zum aktuellen Modus. Bei einem Moduswechsel setzt er sie neu.
  - Die IPC-Aufrufe stehen unter „Speicherung“.
- **Android:**
  - `TalkTheme(dark, accent)` liest einen `AppearanceStore` (einen StateFlow über die SharedPreferences).
  - `primary` und `TalkColors.accent`/`bubbleOwn` kommen aus der Palette.
  - Die Systemleisten folgen dem gewählten Design (`enableEdgeToEdge(SystemBarStyle…)`).
  - `CallActivity` bleibt dunkel.
- **iOS:**
  - `Talk.accent` und `Talk.bubbleOwn` lesen ein beobachtbares `Appearance`.
  - An der Wurzel sitzen `.tint` und `.preferredColorScheme`. Damit auch Sheets und Alerts folgen, setzt die App zusätzlich `overrideUserInterfaceStyle` am Fenster.
  - Das Asset `AccentColor` bekommt die Blau-Werte (Startbildschirm).

## Chat-Menü

Es öffnet sich am Desktop per Rechtsklick auf einen Chat in der Liste, mit der Tastatur über die Kontextmenü-Taste oder Umschalt+F10 auf dem fokussierten Chat. Auf Android und iOS öffnet es langes Drücken.

**Einträge, in dieser Reihenfolge:**

| Eintrag | Wann | Aufruf |
|---|---|---|
| „Als gelesen markieren“, sonst „Als ungelesen markieren“ | nach `unreadMessages > 0` | `markRoomRead(token)`, `markRoomUnread(token)` (`docs/status.md`) |
| „Zu Favoriten hinzufügen“ bzw. „Aus Favoriten entfernen“ | immer | `setFavorite(token, on)` |
| „Benachrichtigungen ›“ | immer | `setNotificationLevel(token, 1/2/3)` |
| „Zu Ordner hinzufügen ›“ | nur bei `foldersSupported` | siehe unten |
| „Aus Ordner entfernen“ | nur solange ein eigener Ordner gewählt ist und der Chat darin steht | `setRoomFolders(token, tagIds ohne diesen Ordner)` |
| „Gruppeneinstellungen“ bzw. „Chat-Info“ | Raumtyp 2 und 3 bzw. alle anderen | öffnet die Info-Seite dieses Chats |

**„Zu Ordner hinzufügen ›“** (Titel des Blatts bzw. Untermenüs: „Ordner wählen“):
- Darin stehen alle Ordner mit `kind == "custom"` aus `folders()` in ihrer Reihenfolge, mit Häkchen, wenn ihre id in `tagIds` des Chats steht.
- Ein Klick schaltet den Ordner um: `setRoomFolders(token, neue Liste)`. Das Menü bleibt dabei offen (Ausnahme iOS, siehe unten).
- Danach kommt ein Trenner und **„Ordner erstellen …“**: Ein Namensfeld wie auf der Seite „Chat-Ordner“ fragt den Namen ab, dann wird der Ordner mit `createFolder(name, [token])` angelegt.
- Ohne eigene Ordner steht dort nur „Ordner erstellen …“.

**„Benachrichtigungen ›“:**
- Eine Auswahl aus „Alle Nachrichten“ (1), „Nur Erwähnungen“ (2) und „Aus“ (3), markiert nach `notificationLevel`.
- Bei Einzelchats (Raumtyp 1, 5 und 6) fehlt „Nur Erwähnungen“.
- Darunter, nach einem Trenner, das Häkchen „Auch bei „Nicht stören““ (`docs/do-not-disturb.md`).

**Fehler:** Die Aufrufe geben `null` oder einen deutschen Text zurück, der als Toast erscheint. Favorit und „Als gelesen“ zeigen die Änderung sofort, denn der Kern sendet `RoomsChanged` vor dem Serveraufruf und nimmt die Änderung bei einem Fehler zurück.

**Je Plattform:**
- **Desktop:**
  - Das vorhandene HTML-Menü (`MessageMenu.tsx`) bekommt Untermenüs und Einträge mit Häkchen oder Radio.
  - Ein Untermenü öffnet sich, wenn man darüberfährt oder → drückt, und schließt mit ← oder Esc.
  - So folgt das Menü Design und Akzentfarbe, was ein natives Menü nicht täte.
- **Android:**
  - Langes Drücken (`combinedClickable`, mit haptischem Feedback) öffnet ein `ModalBottomSheet`. Oben stehen Avatar und Name, darunter die Zeilen.
  - „Zu Ordner hinzufügen“ und „Benachrichtigungen“ öffnen jeweils ein zweites Blatt mit Häkchen bzw. Radio.
- **iOS:**
  - `.contextMenu` an der Zeile.
  - „Zu Ordner hinzufügen“ ist ein verschachteltes `Menu` mit Toggles, „Benachrichtigungen“ ein `Picker` als Menü.
  - Anders als am Desktop schließt das Menü nach einem Ordner-Haken. iOS zeichnet ein offenes Menü nicht neu, der Haken wäre sonst erst beim nächsten Öffnen zu sehen.
  - „Ordner erstellen …“ öffnet einen Alert mit Textfeld.

### Menüs am Desktop

Chat-, Ordner-, Nachrichten- und Medien-Menü haben die Maße von Signal: Zeile 30 hoch, Schrift 13/18, Icon 16 vor jedem Eintrag mit 6 Abstand, Innenrand 6, Ecken 14 außen und 7 innen, Breite 200 bis 300. Die Farben sind unsere, die Icons eigene (`MenuIcons.tsx`). Im Kontomenü bleiben die zweizeiligen Einträge höher.

## Stummgeschaltete Chats in der Liste

`notificationLevel` liefert immer 1, 2 oder 3: Der Kern ersetzt den Server-Standard 0, bei Einzelchats durch 1 und bei Gruppen durch 2, wie Talk selbst.

| Stufe | Liste | Badge an App, Dock bzw. Tray |
|---|---|---|
| 1 „Alle Nachrichten“ | wie bisher | zählt mit |
| 2 „Nur Erwähnungen“ | Zahl der Ungelesenen grau statt in `accent`, außer bei `unreadMention` | zählt nur bei `unreadMention` |
| 3 „Aus“ | kleine durchgestrichene Glocke in `muted` hinter dem Namen, Zahl grau | zählt nicht mit |

Das „@“-Schild bei einer Erwähnung bleibt immer in `accent`.

Was für den Badge zählt, rechnet der Kern: `badge()` liefert `{chats, messages}` nach der rechten Spalte. Mit mehreren Konten ist der Badge die Summe über alle (`docs/accounts.md`).

## Kern-Vertrag

Desktop (`talk-node`) und mobil (`talk-ffi`) bekommen dieselben Aufrufe:

| Aufruf | Rückgabe |
|---|---|
| `setFavorite(token, on)` | Fehlertext oder `null` |
| `setRoomFolders(token, ids)` | Fehlertext oder `null`; danach steht der Chat genau in diesen eigenen Ordnern |
| `markRoomRead(token)` | Fehlertext oder `null` |
| `sortOrder()` | `activity` oder `alphabetical` |
| `setSortOrder(order)` | Fehlertext oder `null`; die Liste folgt über `RoomsChanged` |
| `setNotificationLevel(token, level)` | vorhanden |

Nur in `talk-ffi`, auf dem Desktop schon vorhanden:
- `foldersSupported()`
- `folders()`
- `createCategory(name, tokens)`, gibt `{id, error}` zurück

## Barrierefreiheit

| Element | Bezeichnung |
|---|---|
| Eigener Avatar oben links | „Einstellungen“ |
| Zeile der Startseite | ihr Titel, als Knopf |
| Farbfeld | „{Farbname}“ bzw. „{Farbname}, ausgewählt“ |
| Design-Auswahl | Radiogruppe „Design“ |
| Ansicht-Auswahl (Desktop) | Radiogruppe „Ansicht“ |
| Schrittanzeige der Einrichtung (Desktop) | „Schritt 1 von 2“ bzw. „Schritt 2 von 2“ |
| Bildkarten der Einrichtung (Desktop) | Radiogruppe „Ansicht“, jede Karte mit ihrem Namen |
| „Gruppen und Direktchats trennen“ | Schalter mit Titel und Zustand (Desktop `role="switch"`, Android `Switch`, iOS `Toggle`) |
| Sortierung | Radiogruppe „Sortierung“ |
| Geräte-Auswahl (Desktop) | Radiogruppen „Mikrofon“, „Lautsprecher“ und „Kamera“ |
| Pegelbalken (Desktop) | für Bedienhilfen ausgeblendet, der Satz darunter erklärt ihn |
| Kamera-Vorschau (Desktop) | „Vorschau der Kamera“ |
| Zahnrad oben in der Chatliste (Desktop) | „Einstellungen“ |
| Chat-Zeile | zusätzliche Aktion „Chat-Menü“ (Android `customActions`, iOS `accessibilityActions` bzw. das Kontextmenü, Desktop `aria-haspopup="menu"`) |
| Durchgestrichene Glocke | „stummgeschaltet“, im Label der Zeile |
| Untermenü-Eintrag (Desktop) | `aria-haspopup="menu"` und `aria-expanded`; Einträge mit `menuitemcheckbox` bzw. `menuitemradio` |

## Test

- **Der Demo-Server reicht für alles.** Ihn startet `cargo run -p talk-demo` in `core/`, jede Anmeldung geht. Er speichert Favorit, Ordner eines Chats, Benachrichtigungsstufe und Lesemarke im Speicher.
  - „Sommerfest“ steht dort auf „Aus“.
  - „Gartenprojekt“, „Team Website“ (mit Erwähnung) und „Familie“ haben Ungelesenes.
- **Echte Server:** nur in den Testräumen bzw. dem Bot-1:1, unter `bot-lock.sh`. Echte Chats werden nie als Favorit markiert, stummgeschaltet oder als gelesen markiert.
- **Zu prüfen:**
  - Design umschalten: System, Hell, Dunkel; auch mit offenem Sheet.
  - Alle 10 Farben in hell und dunkel: Knöpfe, eigene Blase, Schalter, Badge, Links.
  - Nach einem Neustart sind die Werte noch da.
  - Einrichtung beim ersten Start (Desktop), mit einem leeren Datenordner: Sie erscheint, die Bildkarten folgen der Auswahl, „Weiter“ und „Zurück“ wechseln die Schritte. Nach „Weiter“ und einem Neustart kommt nur die Anmeldung, ohne „Weiter“ kommt die Einrichtung wieder. Mit einem vorhandenen Konto erscheint sie nie, auch nicht nach dem Abmelden.
  - „Audio und Video“ (Desktop): Nach dem Öffnen der Seite ist kein Gerät offen. „Mikrofon testen“, „Testton abspielen“ und „Vorschau anzeigen“ arbeiten mit dem gewählten Gerät, nach dem Verlassen der Seite sind Mikrofon und Kamera wieder frei. Die Wahl steht nach einem Neustart noch und stimmt mit den Menüs im Anruf überein. Für Tests ohne echte Geräte taugen Chromiums künstliche Geräte (Startoption `--use-fake-device-for-media-stream`).
  - Das Chat-Menü komplett, jeder Eintrag.
  - Stumm-Anzeige und Badge-Zählung wie in der Tabelle oben.
- **Kern:** `cargo test -p talk-core -p talk-demo` (Ende-zu-Ende gegen den Demo-Server).
