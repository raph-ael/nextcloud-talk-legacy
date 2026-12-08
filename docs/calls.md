# Anrufe – Vertrag zwischen Kern und Plattformen

Audio und Video (Kamera), 1:1 und Gruppen, über das Talk High Performance Backend (HPB,
`nextcloud-spreed-signaling` ≥ 2.1) mit Janus-MCU, ohne MCU als Mesh-Fallback. Jeder Anruf
startet mit Ton, die Kamera schaltet man im Anruf zu (Abschnitt „Video“).
Den Bildschirm teilen nur die Desktop-Apps; alle Apps zeigen geteilte Bildschirme an
(Abschnitt „Bildschirmfreigabe“).

**Aufteilung:**
- **Kern** (`core/talk-core/src/call/`): REST, Signaling-Websocket, Anruf-Zustandsautomat,
  alle Wiederholungen und Reconnects, Erkennen eingehender Anrufe (Push, notify_push,
  Raumliste), Klingel-Ende (anderswo angenommen / verpasst).
- **Plattform:** WebRTC (`MediaEngine`), Audio-Routing und -Session, Töne, Systemintegration
  (CallKit, Foreground-Service, Benachrichtigungen, Tray), Oberfläche.

Die Plattform trifft keine Protokollentscheidungen. Sie zeigt `CallView` an und führt
`MediaEngine`-Befehle aus.

## Zustände (`CallState`) und was die Plattform tut

| Zustand | Bedeutung | Text (1:1 / Gruppe) | Ton |
|---|---|---|---|
| `dialing` | ausgehend, Aufbau (Signaling, Beitritt) | „Anrufen …“ | – |
| `ringing` | ausgehend, Gegenseite benachrichtigt, noch niemand da | „Es klingelt …“ / „Warte auf andere …“ | Freizeichen (nur 1:1) |
| `incoming` | eingehend, klingelt hier | „Talk-Anruf“ / „Gruppenanruf“ + `callerName` | Klingelton, Vibration |
| `connecting` | angenommen oder laufendem Anruf beigetreten, Medien im Aufbau | „Verbindung wird hergestellt …“ | – |
| `connected` | Gespräch; `startedAt` gesetzt | Timer m:ss (ab 1 h h:mm:ss) | Verbinden-Ton einmal |
| `reconnecting` | Verbindung verloren, der Kern stellt sie selbst wieder her | „Verbindung wird neu hergestellt …“ (blinkend) | – |
| `ended` | Ende, einmalig mit `endReason`; danach kommt `CallChanged { call: None }` | siehe unten | Auflegen-Ton |

**`endReason`:**
- `hangup` (wir)
- `remoteHangup` „Anruf beendet“
- `noAnswer` „Keine Antwort“
- `declined`
  - Eingehend (wir haben abgelehnt): still. Bei 1:1 beendet der Kern den Anruf auch
    beim Anrufer und auf unseren anderen Geräten (Talk kennt kein Ablehnen: der Kern
    beendet den Anruf „für alle“, das dürfen in 1:1 beide Seiten). Bei Gruppen hört
    nur hier das Klingeln auf.
  - Ausgehend 1:1 (die Gegenseite hat abgelehnt): „Abgelehnt“, Auflegen-Ton.
- `answeredElsewhere` (still)
- `missed` „Verpasster Anruf“
- `failed { code, message }`
  - `code` z. B. `permission`, `lobby`, `e2ee-required`, `no-microphone`, `signaling`,
    `media`, `busy`
  - Die Plattform zeigt `message` kurz an.

Nach `ended` zeigt die Plattform den Endzustand ca. 1,5 s und schließt dann die
Anrufansicht. Neue Anrufe sind sofort möglich.

**Teilnehmer** (`participants`, ohne uns selbst):
- `sessionId` ist der stabile Schlüssel für Kacheln.
- `name`, `userId`: Avatar über `userAvatar(userId, dark)`; bei 1:1 reicht der
  Raum-Avatar.
- `muted`, `speaking` (Rahmen um die Kachel).
- `video`, `peerId`: siehe „Video“.
- `connected`: Ton dieses Teilnehmers kommt an. Ist es `false`, die Kachel abgeblendet
  mit „Verbinde …“ zeigen.

**1:1-Logik wie bei Signal:**
- Die Gegenseite tritt bei → `connected`.
- Die Gegenseite verlässt den Anruf → `ended(remoteHangup)`. Legt sie mit einem unserer
  Clients auf, sofort (Signaling-Nachricht `hangup`). Sonst (Web, offizielle Apps, oder
  die Gegenseite baut die Verbindung neu auf) zeigt der Kern bis zu 6 s `reconnecting`.
- Niemand nimmt binnen 60 s ab → `ended(noAnswer)`.
- Eingehend klingelt es höchstens 55 s, dann `ended(missed)` (vor dem 60-s-Limit von
  iOS/CallKit).

**Gruppe:** Der Anruf läuft, solange wir drin sind. Allein im Anruf heißt `ringing` bzw.
„Warte auf andere …“.

**Ablehnen:** siehe `declined` oben: Bei 1:1 endet der Anruf auch beim Anrufer
(„Abgelehnt“), bei Gruppen hört nur hier das Klingeln auf.

**Wenn das System die App nach dem Ablehnen anhält** (iOS nach dem Ende in CallKit): Der
Kern beendet den Anruf für den Anrufer erst nach `ended(declined)`, in einer eigenen
Anfrage. Die Plattform hält deshalb Hintergrundzeit, bis `declineCallAndWait` zurück ist.
Sonst sieht der Anrufer nach 60 s „Keine Antwort“.

**Wenn das System das Klingeln selbst beendet oder verweigert** (Zeitlimit von CallKit,
Fokus, Sperre): Das ist kein Ablehnen. Die Plattform ruft `missCall`, bevor sie angehalten
wird. Ohne den Aufruf bleibt der Anruf im Kern auf `incoming`, bis die App wieder läuft,
und so lange sind alle Konten besetzt.

**Ein Anruf gleichzeitig:**
- Ein zweiter eingehender Anruf während eines Anrufs klingelt nicht. Der Kern meldet ihn
  als verpassten Anruf, einmal, egal ob er per Push, notify_push oder Raumliste ankommt.
- `startCall` während eines Anrufs schlägt fehl (`Call { code: "busy" }`).
- Das gilt **über alle Konten des Prozesses** (`docs/accounts.md`): Klingelt oder läuft ein
  Anruf in einem Konto, sind alle anderen besetzt.
  - Sind zwei Konten desselben Servers im selben Raum, klingelt der Anruf nur im ersten.
    Das zweite bleibt still und meldet ihn auch nicht als verpasst.
  - `CallChanged { call: None }` kommt, bevor ein anderes Konto klingeln oder anrufen kann.
  - Geht die Anruf-Aufgabe verloren (Absturz), räumt der Kern trotzdem auf: `CallChanged
    { call: None }`, und der nächste Anruf ist möglich.

## Events

`CallChanged { call: CallView | None }` kommt bei jeder Änderung: Zustand, Teilnehmer,
Stumm, Sprechen (gedrosselt auf höchstens ca. 4/s). `currentCall()` liefert den aktuellen
Stand, z. B. nach einem Neustart der Activity bzw. des Fensters.

`CallMissed { token, roomName, callerName, isGroup }` kommt, wenn ein eingehender Anruf
verpasst wurde: nicht angenommen (Ende mit `missed`) oder während eines anderen Anrufs
eingegangen (der klingelt dann nicht). Dafür eine Benachrichtigung „Verpasster Anruf“ zeigen.
Es kommt auch für Einzelanrufe, die verpasst wurden, während die App nicht lief oder nicht
verbunden war: einmal, nach dem Start bzw. der Wiederverbindung, und nur wenn der Anruf
nicht älter als 24 Stunden ist. Beim allerersten Lauf wird nichts nachgemeldet.

Steht der eigene Status auf „Nicht stören“, klingelt der Kern nicht und meldet nichts als
verpasst, außer in Chats, die als wichtig markiert sind. Der Server sendet dann auch keinen
Push (`docs/notifications.md`).

Klingeln funktioniert auch ohne `setMediaEngine`. Annehmen ohne MediaEngine endet mit
`failed{no-media-engine}`. `createPeer` kommt nie vor `acceptCall` bzw. `startCall`, und
`stopAudio` kommt bei jedem Ende nach `startAudio`, immer vor `CallChanged { None }`.

**Logs:**
- Android/iOS: `initLogging(sink, filter)` mit einer eigenen `LogSink`-Implementierung
  (Android → `android.util.Log`, iOS → `os.Logger`).
- Desktop: `initLogging(filter)` bzw. die Umgebungsvariable `TALK_LOG`. Die Logs gehen auf
  stderr.
- Filter wie `RUST_LOG`, z. B. `talk_core=info,talk_core::call=debug`.

## Methoden der Session

| Methode | Wirkung |
|---|---|
| `setMediaEngine(engine)` | einmal nach dem Erzeugen der Session |
| `startCall(token, silent, callId?)` | anrufen bzw. laufendem Anruf beitreten; `silent=true`: niemand wird angeklingelt (nur Tests) |
| `acceptCall(token)` | eingehenden Anruf annehmen |
| `declineCall(token)` | Klingeln hier beenden |
| `declineCallAndWait(token, timeoutMs)` | wie `declineCall`, kehrt aber erst zurück, wenn der Anruf bei 1:1 auch beim Anrufer beendet ist (oder die Zeit um ist); nur Android/iOS |
| `missCall(token)` | das System hat das Klingeln ohne Antwort beendet oder den Anruf gar nicht gezeigt: Ende als `missed` mit `CallMissed`, beim Anrufer klingelt es weiter; nur Android/iOS |
| `missCallAndWait(token, timeoutMs)` | wie `missCall`, kehrt zurück, sobald der Anruf hier weg ist |
| `hangUp()` | auflegen / Wählen abbrechen |
| `hangUpAndWait(timeoutMs)` | auflegen und warten, bis der Server es weiß (vor dem Beenden der App; `shutdown` legt nur best effort auf) |
| `setCallMuted(bool)` | stumm |
| `setCameraEnabled(bool)` | Kamera an/aus (Abschnitt „Video“) |
| `setScreenShare(bool)` | Bildschirm teilen an/aus, nur Desktop (Abschnitt „Bildschirmfreigabe“) |
| `currentCall()` | aktueller `CallView` oder nichts |
| `userAvatar(userId, dark)` | Avatar für Gruppen-Kacheln |
| `networkChanged()` | gibt es schon; bei jedem Netzwechsel aufrufen (sofortiger Reconnect, ICE-Restart) |
| `startRecording(video)` | Aufnahme starten (nur bei `canRecord`), Fehler mit lesbarer `message` |
| `stopRecording()` | Aufnahme beenden |
| `consentToRecording()` | Antwort auf `recordingConsentPending`: Zustimmung, der Kern tritt dann bei |
| `recordingNotices()` | eigene Aufnahmen, über die noch nicht entschieden ist (Änderungen: `RecordingsChanged`) |
| `recordingTexts(id)` | Zusammenfassung und Transkript einer solchen Aufnahme |
| `callTexts(token, messageId)` | dasselbe für eine Anruf-Karte im Chat |
| `shareRecording(id)` | „Für alle in den Chat stellen“: Aufnahme, Transkript und Zusammenfassung, still |
| `dismissRecording(id)` | „Nur für mich behalten“ (die Dateien bleiben) |

## Aufnahme

Die Aufnahme macht der Aufnahme-Server von Nextcloud, nicht die App. Er tritt dem Anruf
unsichtbar bei. Der Kern zeigt nur den Stand an und startet bzw. stoppt die Aufnahme.

**`CallView`:**

| Feld | Bedeutung |
|---|---|
| `recording` | `off`, `startingAudio`, `startingVideo`, `audio`, `video`, `failed`. Kommt live vom Server, auch wenn jemand anderes (z. B. im Web) die Aufnahme startet. |
| `canRecord` | Wir dürfen aufnehmen: Aufnahme-Server vorhanden, wir sind Moderator (eingeloggt) und im Anruf. Nur dann die Bedienelemente zeigen. |
| `recordingConsentPending` | Der Server verlangt eine Zustimmung, bevor wir dem Anruf beitreten. Der Kern wartet im Zustand `connecting` bis zu 2 min. Dialog zeigen, dann `consentToRecording()` oder `hangUp()`. Ohne Antwort endet der Anruf mit `failed{recording-consent}`. |

**Oberfläche (alle Plattformen gleich):**
- **Anzeige für alle** bei `recording` ≠ `off`:
  - Oben im Anrufbildschirm ein roter Punkt mit „Aufnahme läuft“ (der Punkt pulsiert sanft).
  - `starting*`: „Aufnahme startet …“.
  - `failed`: nur für `canRecord` „Aufnahme fehlgeschlagen“.
  - Die Anzeige erscheint auch in der Leiste „Zurück zum Anruf“ (● REC) und in der System-Anrufanzeige, wo möglich.
- **Ansage**, sobald `recording` zu `audio`/`video` wird (auch beim Beitritt in eine laufende Aufnahme):
  - Toast „Dieser Anruf wird aufgezeichnet“
  - ein leiser selbst erzeugter Hinweiston
  - TalkBack/VoiceOver-Ansage
- **Bedienung nur bei `canRecord`:**
  - Knopf „Mehr“ (⋯) in der Steuerleiste; der Video-Platz bleibt frei.
  - Menü „Audio aufnehmen“ / „Video aufnehmen“. Läuft eine Aufnahme: „Aufnahme beenden“ mit Rückfrage „Aufnahme beenden?“.
  - Fehler als Toast.
  - Video zeichnet die Talk-Weboberfläche auf (Avatare, Bildschirmfreigaben aus dem Web).
- **Zustimmung** (`recordingConsentPending`): Dialog „Dieser Anruf kann aufgezeichnet werden“ mit [Abbrechen] → `hangUp()` und [Zustimmen und beitreten] → `consentToRecording()`. Er erscheint auch nach „Annehmen“ (iOS: nach dem Annehmen über CallKit in der App).

### Nach dem Anruf
Wer die Aufnahme gestartet hat, bekommt sie in seine Dateien. Andere sehen sie erst, wenn sie im Chat steht. Der Server meldet Aufnahme, Transkript und Zusammenfassung einzeln, der Kern macht daraus **einen** Hinweis je Aufnahme.

**Oberfläche:**
- **Chatliste:** kein Block über der Liste. In der Zeile des Chats steht vor der Vorschau „Aufnahme bereit · “ in der Akzentfarbe, in der kompakten Ansicht ein Punkt. Ist nur etwas fehlgeschlagen, steht dort `failure`.
- **Chat:** oben unter der Kopfzeile eine Karte je Aufnahme, zuerst nur die neueste, darunter „N weitere Aufnahmen“.
  - Titel: „Aufnahme vom ‹`recorded`›“
  - Darunter „Nur du siehst sie.“ Bei `textsPosted`: „Die Aufnahme siehst nur du. Der Text steht schon im Chat.“ Dahinter `failure`, wenn es eines gibt.
  - Player. Ein Video öffnet in Nextcloud („Video ansehen“).
  - „Transkript“ (bzw. „Zusammenfassung“) öffnet die Seite des Anrufs mit `recordingTexts(id)`.
  - **[Für alle in den Chat stellen]** → `shareRecording(id)`
  - **[Nur für mich behalten]** → `dismissRecording(id)`, danach der Hinweis „Du findest die Aufnahme in der Chat-Info bei den Medien unter „Aufnahmen“.“ (`docs/media.md`)
  - Ohne `canShare`: nur `failure` und [OK] → `dismissRecording(id)`.
- **Systembenachrichtigung:** eine leise je Aufnahme, „Aufnahme bereit“ mit dem Namen des Chats. Am Handy kommt sie per Push (`docs/notifications.md`).

**Was der Kern tut:**
- `RecordingsChanged { items }` liefert immer die ganze Liste, `recordingNotices()` den aktuellen Stand.
  - Das erste Event nach dem Start ist der Ausgangsstand und kommt immer, auch leer. Dafür keine Systembenachrichtigung zeigen.
  - Ids, die später dazukommen, sind neu. Die `id` bleibt gleich, wenn Transkript und Zusammenfassung dazukommen.
- `RecordingNotice`: `{ id, token, roomName, recorded, timestamp, recording, hasTranscript, hasSummary, textsPosted, canShare, failure }`
- Geteilt wird still, also ohne Push. Was schon im Chat steht, wird nicht noch einmal geteilt.
- Die Entscheidung gilt auch für Teile, die erst später fertig werden (30 Tage lang, auch nach einem Neustart).
- Transkript und Zusammenfassung stellt der Kern frühestens 60 s nach ihrer Meldung in den Chat. So kommt ihm ein Bot zuvor, der das selbst tut.
- Der Kern holt die Hinweise beim Start, bei jeder notify_push-Benachrichtigung, bei einem Push der Art `Recording` und nach einer eigenen Aufnahme 15 min lang alle 30 s.

### Anruf im Chat
- **Zeile:** Ein beendeter Anruf ist eine Systemzeile „Anruf · 32 Min. · 4 Personen“. Die Meldungen über Beginn und Aufnahme stehen nur da, solange der Anruf läuft.
- **Karte** (`kind == "call"`, `MessageView.call`): Was von einer Aufnahme im Chat steht, ist eine Karte, egal ob ein Mensch die Dateien geteilt oder ein Bot die Zusammenfassung geschrieben hat. Die Zeile direkt darüber geht in ihr auf.
  - In der Mitte, höchstens 380 breit, ohne Namen und Bild des Absenders.
  - `title`, darunter `recorded`, die ersten Zeilen der Zusammenfassung (nach unten ausgeblendet), Player oder „Video ansehen“, „Transkript“.
  - Ist `summary` leer und `hasSummary` gesetzt, holt die Plattform den Text mit `callTexts(token, id)`.
  - Antippen der Zusammenfassung oder von „Transkript“ öffnet die Seite des Anrufs: Player, Zusammenfassung, Transkript, je mit „Kopieren“.
- **Menü der Karte:** kein Antworten, Reagieren oder Bearbeiten. „Löschen“ nur, wenn `ownIds` nicht leer ist und `canChat` gilt. Es löscht alle `ownIds` mit `deleteMessage`. Rückfrage „Aus dem Chat löschen?“, „Was du von diesem Anruf in den Chat gestellt hast, wird für alle gelöscht. Die Dateien bleiben in deiner Nextcloud.“
- **Zusammen gehören** Nachrichten mit demselben Dateinamen (`Recording ‹Datum› ‹Uhrzeit›`) mit höchstens einer Stunde Abstand. Was später geteilt wird, bekommt eine eigene Karte am Ende des Chats.
- **Für andere Bots:** Eine Zusammenfassung als Text gehört zur Karte, wenn ihre `referenceId` `call-summary:‹Dateiname ohne Endung›` ist. Eine Überschrift mit 📞 im ersten Absatz fällt auf der Karte weg. Auch hier gilt: mit `silent: true` senden.

## Video

**Grundprinzip:** Jede Peer-Verbindung hat von Anfang an einen Audio- **und** einen
Video-Transceiver. Die Kamera schaltet man, indem man ihren Track an den Video-Sender hängt
(`replaceTrack`) bzw. abnimmt. Es gibt keine Neuverhandlung, also kein SDP und keine
MCU-Runde. Kamera an ist dadurch sofort da, und Reconnects ändern nichts.

**Kern ↔ Server:**
- Wir treten immer mit Flags 7 bei (im Anruf | Audio | Video), wie der Web-Client mit
  Kamera. Die anderen abonnieren uns dann mit Video.
- Ob die Kamera gerade an ist, sagt Signaling `unmute`/`mute` mit `payload.name: "video"`.
  Es geht an alle und an jeden Neuen. Das Web zeigt daraufhin Video bzw. Avatar.
- Abonnements fragen beim MCU per `selectStream` die passende Simulcast-Stufe an, denn
  Web-Clients senden drei: bis 2 Videos die volle, bis 6 die mittlere, sonst die kleinste.
- Offers, Answers und Kandidaten mit `roomType: "screen"` gehören zur Bildschirmfreigabe
  und berühren nie die Kamera-/Ton-Verbindung der Person.

**`CallView`:**
- `cameraOn`: unsere Kamera ist an.

**`CallParticipant`:**
- `video`: Die Kamera der Person ist an. Das gilt bei Flag 4, solange sie kein
  `mute video` geschickt hat.
- `peerId`: die Verbindung (MediaEngine-Peer), die ihren Ton und ihr Video trägt.
  Video-Tracks dieses Peers gehören auf ihre Kachel.

**Plattform:**
- `setCameraEnabled(true)` (MediaEngine) öffnet die Kamera und hängt den Track an den
  Video-Sender jedes Publisher- und Mesh-Peers. `false` nimmt ihn ab und stoppt die Kamera,
  die Kamera-LED geht aus.
- Der Kern ruft es nach jedem neuen Publisher- bzw. Mesh-Peer erneut auf. Ist die Kamera
  schon offen, nur anhängen.
- Fehler: Gibt es keine Kamera, ist sie verweigert, abgezogen oder von einer anderen App
  belegt, meldet die Plattform `mediaCameraState(false)`. Der Kern setzt dann `cameraOn`
  zurück und sagt es den anderen. Den Grund zeigt die Plattform selbst als Hinweis.
- `stopAudio` gibt auch die Kamera frei.
- Video der anderen anzeigen, solange `video` gesetzt ist **und** Bilder ankommen. Sonst den
  Avatar zeigen, z. B. wenn der Track `muted` ist oder seit über 2 s keine Frames kamen.

**Qualität:**
- VP8 (`videocodec` in der Publisher-Offer).
- Desktop 1280×720@30, höchstens 1,5 Mbit/s.
- Mobil 640×480@24, höchstens 600 kbit/s, schwache Geräte 480×360.
- `degradationPreference: balanced`.

**Oberfläche (alle Plattformen gleich):**
- **Steuerleiste:** Chats · Ausgabe · **Kamera** · Mehr · Stumm · Auflegen.
  - Der Kamera-Knopf ist durchgestrichen, solange die Kamera aus ist.
  - Bezeichnung „Kamera einschalten“ / „Kamera ausschalten“.
  - Desktop-Kürzel Strg/⌘+Shift+V.
  - Am Handy stehen die Knöpfe 20 auseinander, mit „Mehr“ (sechs Knöpfe) 12.
  - Am Desktop gibt es keinen Knopf „Ausgabe“. Dort tragen Kamera und Stumm je einen Pfeil
    für die Gerätewahl („Desktop-Geräte wie bei Meet“).
- **Während des Anrufs in andere Chats:**
  - Der Knopf „Chats“ (Sprechblase, am Desktop mit Beschriftung) verkleinert die
    Anrufansicht. Dasselbe tun der Pfeil oben links („Zu den Chats“) und unter Android die
    Zurück-Taste.
  - Am Desktop verliert „Chats“ in schmalen Fenstern (bis 560 breit) die Beschriftung und wird
    ein runder Knopf. Darunter rücken die Knöpfe zusammen (bis 500: Abstand 12, bis 440:
    Knöpfe 44, Abstand 6). Kein Knopf wird gestaucht.
  - Danach ist die App frei bedienbar: Chatliste, jeder Chat, Einstellungen. Der Anruf läuft
    weiter.
  - Über der App steht die Leiste „Zurück zum Anruf“ mit der Dauer. Ein Klick oder Tippen
    öffnet die Anrufansicht wieder.
  - Gesperrt bleibt nur der Wechsel in ein anderes Konto (`docs/accounts.md`).
  - Ein neuer Anruf öffnet immer in der vollen Ansicht.
- **Jeder Anruf startet ohne Kamera**, auch beim Annehmen. Es gibt keinen eigenen
  „Videoanruf“.
- **1:1:** Das Video der Gegenseite füllt die Bühne, ohne Video der Avatar wie bisher.
- **Gruppe:** In der Kachel das Video statt des Avatars, Sprech-Rahmen und Stumm-Symbol
  bleiben.
- **Eigene Vorschau:** Eine kleine Kachel unten rechts, gespiegelt, nur solange die eigene
  Kamera an ist. Am Handy gibt es dort einen Knopf „Kamera wechseln“ (vorn/hinten).
- **Mobil:**
  - Kamera an → ohne Headset auf den Lautsprecher, kein Näherungssensor, der Bildschirm
    bleibt an.
  - Verlässt man die Anrufansicht (minimiert, andere App), wird die Kamera pausiert. Für
    die anderen ist das „Video aus“.
  - Zurück in der Ansicht läuft sie weiter. Das ist kein Kamera-Foreground-Service, und es
    gibt keinen Konflikt mit der Chat-Kamera.
- **Desktop-Geräte wie bei Meet:**
  - Alle `getUserMedia`-Aufrufe laufen über einen seriellen Gerätemanager.
  - Folgt man dem Systemstandard, schaltet ein neues Headset sofort um. Ein Hinweis zeigt
    „Mikrofon: …“ / „Lautsprecher: …“.
  - Wird ein gewähltes Gerät abgezogen, geht es zurück zum Standard. Kommt es wieder,
    zurück zum gewählten Gerät.
  - Ein beendeter Track (Ruhezustand, USB) wird mit Backoff neu geöffnet. Danach kommt der
    Hinweis mit „Erneut versuchen“.
  - Wird die Kamera abgezogen, geht sie aus. Kommt sie binnen 60 s wieder, geht sie wieder
    an.
  - **Gerätewahl an Stumm und Kamera:** Beide Knöpfe tragen rechts einen kleinen Pfeil nach
    oben. Der Pfeil ist ein eigener Knopf, mit dem Hauptknopf zu einer Form verbunden. Der
    Hauptknopf schaltet wie bisher, der Pfeil öffnet ein Menü über der Leiste.
    | Pfeil | Bezeichnung | Menü |
    |---|---|---|
    | an Stumm | „Mikrofon und Lautsprecher wählen“ | Abschnitt „Mikrofon“ mit Pegel, Abschnitt „Lautsprecher“ mit „Testton abspielen“ |
    | an Kamera | „Kamera wählen“ | Abschnitt „Kamera“ mit Vorschau |
    - Jeder Abschnitt beginnt mit „Systemstandard“, darunter die Geräte. Das gewählte hat
      ein Häkchen. Eine Auswahl wechselt den laufenden Anruf sofort.
    - Der Pegel zeigt das Mikrofon des Anrufs, stumm bleibt er leer.
    - Die Vorschau zeigt das laufende Bild. Ist die Kamera aus, kommt sie erst mit „Vorschau
      anzeigen“ (das Kameralicht geht nicht an, nur weil das Menü aufgeht).
    - Ganz unten steht in beiden Menüs, durch eine Linie getrennt, „Audio- und
      Videoeinstellungen“. Der Eintrag schließt das Menü, verkleinert die Anrufansicht und
      öffnet die Einstellungsseite „Audio und Video“ (`docs/settings.md`). Der Anruf läuft
      weiter.
    - Es ist höchstens ein Menü offen. Ein Klick daneben, Esc oder ein zweiter Klick auf den
      Pfeil schließt es. Solange es offen ist, ist der Pfeil hervorgehoben.
    - Nach dem Ende des Anrufs sind die Pfeile gesperrt wie die anderen Knöpfe.
    - In schmalen Fenstern gelten die Stufen von oben (560, 500, 440). Die Pfeile werden
      nicht gestaucht, die Menüs bleiben ganz im Fenster.
  - Vollbild per Knopf und Doppelklick.

## Bildschirmfreigabe

**Wer:** Teilen können nur die Desktop-Apps (Linux, macOS). Android und iOS zeigen geteilte
Bildschirme nur an. Zuerst nur das Bild, kein Systemton.

**Grundprinzip:** Eine Freigabe ist ein zweiter Datenstrom der Person, mit eigenen
Verbindungen. Die Kamera-/Ton-Verbindung bleibt davon unberührt.

**Kern ↔ Server** (wie der Web-Client; es gibt kein Flag „teilt gerade“):
- **MCU:**
  - Wir bauen einen eigenen, nur sendenden Publisher (`roomType: "screen"`, mit
    `broadcaster` = eigene Session) auf.
  - Sobald er verbunden ist, schicken wir jedem Teilnehmer im Anruf `sendoffer`
    (`roomType: "screen"`). Neue Teilnehmer bekommen es ebenfalls.
  - Der MCU bietet ihnen dann den Bildschirm an.
- **Mesh:**
  - Eine nur sendende Verbindung pro Teilnehmer, deren Offer `broadcaster` trägt.
  - Ein Offer ohne `broadcaster` heißt „teile du deinen Bildschirm“ und wird ignoriert.
- **Ende:**
  - Wir schicken `unshareScreen` an die eigene Session (MCU: der Server schließt den
    Publisher) und an den ganzen Raum. Im Mesh geht es an jeden Empfänger.
  - Empfangen wird `unshareScreen` in jeder dieser Formen. Auch wenn die Person den Anruf
    verlässt, endet ihre Freigabe.
- **Empfang:**
  - Eine Bildschirm-Offer ergibt eine eigene, nur empfangende Verbindung.
  - Bricht sie ab, fragt der Kern beim MCU selbst mit `requestoffer` (`roomType:
    "screen"`) nach. Kommt dabei ein Fehler, hat die Person aufgehört zu teilen.
- **Robustheit:**
  - Nach einem Rejoin baut der Kern unsere Freigabe von selbst neu auf.
  - Klemmt der Bildschirm-Publisher trotz ICE-Restart, startet der Kern nur die Freigabe
    neu. Nach drei Fehlversuchen beendet er sie, statt den Anruf zu stören.
  - Kein Simulcast für Bildschirme.
- **Berechtigung:** Talk-Berechtigung 64 („Bildschirm teilen“). Lehnt der Server die
  Freigabe ab, endet sie, und `canShareScreen` wird `false`.

**`CallView`:**
- `screenSharing`: Wir teilen gerade.
- `canShareScreen`: Die Unterhaltung erlaubt uns das Teilen. Ohne das ist der Knopf
  ausgegraut.
- `screens`: `[{ sessionId, name, peerId }]`, die Bildschirme der anderen, die neueste
  zuerst. Die erste kommt auf die Bühne. Der Video-Track des Peers `peerId` ist der
  Bildschirm.

**Session und MediaEngine:**
- **Desktop, Ablauf:**
  1. Die Plattform holt zuerst den Bildschirm-Stream (die Auswahl macht die eigene UI).
  2. Dann ruft sie `setScreenShare(true)`.
  3. Der Kern legt Peers vom Typ `screenPublisher` an. An jeden hängt die Plattform den
     aktuellen Bildschirm-Track.
- **`setScreenShare(false)` oder das Ende durch den Kern** (Server lehnt ab, Anruf
  vorbei): Der Kern ruft `stopScreen()`, und die Plattform beendet den Track. Damit geht die
  Aufnahme-Anzeige des Systems aus.
- **Track endet von selbst:** Dazu zählen „Freigabe beenden“ des Systems, das Schließen des
  geteilten Fensters, der Ruhezustand und das Neuladen des Renderers. Die Plattform meldet
  dann `{ type: "screenState", on: false }`, und der Kern beendet die Freigabe sauber.
- **`screenSubscriber`:** nur empfangen, wie angeboten. Android und iOS bekommen dafür
  `subscriber` (die FFI bildet es ab) und brauchen keine eigene Behandlung. Sie teilen nie,
  deshalb gibt es dort weder `setScreenShare` noch einen `screenPublisher`.
- **Pegel:** Der Pegel eines Bildschirm-Peers zählt nicht als Sprechen.

**Qualität (Desktop):**
- `contentHint = "detail"`, höchstens 1920×1080, 15 fps (höchstens 30).
- Höchstens 2,5 Mbit/s, `degradationPreference: maintain-resolution`, VP8.

**Oberfläche:**
- **Desktop-Leiste:** Chats · Kamera mit Pfeil · **Teilen** · Mehr · Stumm mit Pfeil · Auflegen.
  - Der Knopf heißt „Bildschirm teilen“, aktiv „Teilen beenden“.
  - Ohne `canShareScreen` ist er ausgegraut.
  - Kürzel Strg/⌘+Shift+E.
- **Auswahl wie bei Meet:**
  - Ein eigener Dialog mit den Reitern „Ganzer Bildschirm“ und „Fenster“, mit
    Vorschaubildern. Das eigene Talk-Fenster ist nicht in der Liste.
  - Unter Linux/Wayland stattdessen direkt der System-Dialog (Portal).
  - **macOS** ohne Freigabe „Bildschirmaufnahme“: ein Hinweis mit Link in die
    Systemeinstellungen. Danach muss Talk neu gestartet werden.
- **Während man selbst teilt:**
  - Eine Leiste „Du teilst deinen Bildschirm · Beenden“.
  - Der eigene Bildschirm erscheint nur als kleine Kachel, nie groß (kein Spiegelkabinett).
  - Die Kamera läuft unabhängig weiter.
- **Präsentationsansicht beim Empfang:**
  - Der Bildschirm füllt die Bühne, immer eingepasst und nie beschnitten, mit dem Schild
    „Bildschirm von …“.
  - Die Teilnehmer stehen am Desktop rechts als Leiste (bei schmalen Fenstern unten), am
    Handy als Reihe darunter.
  - Bei mehreren Freigaben liegt die neueste auf der Bühne, die anderen lassen sich in der
    Leiste anwählen.
  - Endet die letzte Freigabe, kommt die normale Ansicht zurück.
- **Mobil:**
  - Zoomen mit zwei Fingern, Verschieben, Doppeltippen.
  - Solange ein Bildschirm gezeigt wird, darf man ins Querformat drehen; die Drehsperre des
    Systems gilt. Danach geht es wieder ins Hochformat.
  - Im Querformat blendet die Steuerleiste aus; Tippen holt sie zurück.

## MediaEngine (Plattform implementiert, Kern ruft auf)

```
createPeer(peerId, kind, iceServers)        kind: publisher | subscriber | mesh
                                            (Desktop zusätzlich screenPublisher | screenSubscriber)
createOffer(peerId, iceRestart)
createAnswer(peerId)
setRemoteDescription(peerId, sdpType, sdp)  sdpType: offer | answer
addRemoteCandidate(peerId, candidate)       { candidate, sdpMid, sdpMLineIndex }
closePeer(peerId)
setMicrophoneEnabled(enabled)
setCameraEnabled(enabled)
startAudio(callId)
stopAudio(callId)
stopScreen()                                nur Desktop (Bildschirmfreigabe)
```

**Regeln:**
1. Alle Befehle sind nicht blockierend und kommen auf einem Hintergrund-Thread an. Pro
   `peerId` streng der Reihe nach ausführen (serielle Queue pro Peer). Zwischen Peers ist
   die Reihenfolge egal.
2. Eine `peerId` wird nie wiederverwendet. Befehle für unbekannte oder geschlossene IDs
   ignorieren und für sie nie etwas melden.
3. **`kind`:**
   - `publisher`: nur Senden (`sendonly`), eigenes Mikrofon und eigene Kamera.
   - `subscriber`: nur Empfangen (`recvonly`), ein Teilnehmer vom MCU.
   - `mesh`: Senden und Empfangen zu einem Teilnehmer (ohne MCU).
   - Immer ein Audio- (Opus) und ein Video-Transceiver (VP8), auch ohne Kamera (siehe
     „Video“).
   - `screenPublisher` (Desktop): nur ein Video-Transceiver `sendonly` mit dem
     Bildschirm-Track.
   - `screenSubscriber`: nur Empfangen, wie angeboten (siehe „Bildschirmfreigabe“).
4. `iceServers` direkt in die `RTCConfiguration` übernehmen (`urls`, `username`,
   `credential`). Bundle-Policy `max-bundle`, RTCP-Mux `require`, Continual Gathering an
   (Android/iOS), damit der Kern bei Netzwechseln nachziehen kann.
5. `createOffer`/`createAnswer` setzen die Beschreibung auch lokal
   (`setLocalDescription`) und melden sie dann mit `mediaLocalDescription`.
6. Jeden lokalen ICE-Kandidaten mit `mediaLocalCandidate` melden. Das Ende der Kandidaten
   (`null`) nicht melden.
7. Zustandsänderungen mit `mediaPeerState(peerId, state)` melden:
   - Zustände: `new`, `connecting`, `connected`, `disconnected`, `failed`, `closed`.
   - Quelle ist der `connectionState` der PeerConnection, sonst der ICE-Zustand.
   - `failed` muss auch dann kommen, wenn nur einer der beiden es meldet.
8. Fehler einer Operation (SDP ungültig usw.) mit `mediaPeerError(peerId, message)`
   melden. Der Kern entscheidet, ob neu aufgebaut wird.
9. Pegel ca. alle 300 ms mit `mediaAudioLevel(peerId, 0…1)` melden: je Subscriber bzw.
   Mesh-Peer der empfangene Pegel, für den Publisher der eigene Mikrofonpegel.
10. **Audio:**
    - Vor `startAudio(callId)` darf kein Mikrofon laufen und kein Anruf-Audio aktiv sein.
      Es kommt beim Wählen (ausgehend) bzw. beim Annehmen.
    - `stopAudio(callId)` gibt Mikrofon, Audiofokus und Routing frei. Danach den vorherigen
      Audio-Zustand wiederherstellen.
    - **iOS:** `useManualAudio = true`. Audio wirklich erst aktivieren, wenn
      `startAudio` gekommen ist **und** CallKit `didActivate` gemeldet hat.
11. `setMicrophoneEnabled(false)` schaltet nur den Track ab, ohne Neuverhandlung.
    Stummschaltung bleibt über Reconnects erhalten, der Kern ruft es nach jedem
    `createPeer(publisher)` erneut auf.
12. Sprachnachrichten-Wiedergabe und -Aufnahme bei `startAudio` beenden.

**Desktop (napi):**
- Der Kern läuft im Main-Prozess, die `MediaEngine` im Renderer.
- Befehle kommen als JSON über den Callback von `setMediaEngine((command) => …)`:
  `{ cmd: "createPeer", peerId, kind, iceServers }`, `{ cmd: "createOffer", peerId,
  iceRestart }`, `{ cmd: "setRemoteDescription", peerId, sdpType, sdp }`,
  `{ cmd: "addRemoteCandidate", peerId, candidate: { candidate, sdpMid, sdpMLineIndex } }`,
  `{ cmd: "closePeer", peerId }`, `{ cmd: "setMicrophoneEnabled", enabled }`,
  `{ cmd: "setCameraEnabled", enabled }`, `{ cmd: "startAudio", callId }`,
  `{ cmd: "stopAudio", callId }`, `{ cmd: "stopScreen" }`.
- Main leitet sie per IPC in derselben Reihenfolge an den Renderer weiter.
- Meldungen gehen über `mediaReport(json)` zurück: `{ type: "localDescription", peerId,
  sdpType, sdp }`, `{ type: "localCandidate", peerId, candidate }`, `{ type: "peerState",
  peerId, state }`, `{ type: "peerError", peerId, message }`, `{ type: "audioLevel",
  peerId, level }`, `{ type: "cameraState", on: false }`, `{ type: "screenState", on: false }`.

## Ablauf (zur Orientierung, macht alles der Kern)

**Ausgehend mit MCU:**
1. Signaling-Settings (frische TURN-Daten) und Capabilities zugleich holen.
2. Websocket `hello`.
3. `POST room/{t}/participants/active`.
4. WS `room`, auf Bestätigung warten.
5. `POST call/{t}` (flags 3) → `ringing`.
6. `createPeer(publisher)` → `createOffer` → Offer an die eigene Session → Answer vom MCU
   → `setRemoteDescription`.
7. Für jede Session mit Ton im Anruf: `requestoffer` → Offer vom MCU →
   `createPeer(subscriber)` + `setRemoteDescription(offer)` + `createAnswer` → Answer an den
   MCU.
8. Kommt jemand neu dazu, baut er seinen Publisher erst auf:
   - Signaling-Server ab 2.2 (Version im `welcome` des Websockets): `requestoffer` geht
     sofort hinaus. Der Server hält die Anfrage und antwortet, sobald der Publisher sendet.
   - Ältere oder unbekannte Version: `requestoffer` erst nach 1,5 s. Diese Server verlieren
     eine so frühe Anfrage, warten 10 s und melden einen Fehler.

**Eingehend:**
1. Push, notify_push oder Raumliste melden den Anruf → `incoming`.
2. Der Kern fragt alle 5 s `call/{t}/notification-state`. Wurde anderswo angenommen oder
   beendet, kommt `ended`.
3. `acceptCall` → `connecting` → wie ausgehend ab Schritt 1, aber ohne Klingeln.

**Stabilität (alles im Kern):**
- Websocket: Resume binnen 30 s mit bestehenden Peers. Danach Neuaufbau (Raum, Anruf, alle
  Peers).
- Publisher: kommt binnen 10 s keine Answer → neu. ICE `failed` → ICE-Restart, nach 5 s
  ohne Erfolg kompletter Neuaufbau.
- Subscriber: `requestoffer` alle 8 s wiederholen. Bei `failed` → neue Subscription.

## Wo sich ein Anruf starten lässt

Den Anruf-Knopf im Chat-Kopf gibt es nur bei Einzelchats (`roomType` 1), Gruppen (2) und öffentlichen Unterhaltungen (3). Bei Talk-Updates (4), ehemaligen Einzelchats (5) und „Notizen an mich“ (6) erscheint er nicht, die Suche im Kopf bleibt. Einen anderen Weg, einen Anruf zu starten, haben die Clients nicht.

## Plattform-Integration

**Android** (selbst verwaltet wie Signal, ohne Telecom):
- `CallService` als Foreground-Service mit Typ `phoneCall|microphone`.
- Laufender Anruf: `CallStyle.forOngoingCall`.
- Eingehend: Kanal HIGH mit Full-Screen-Intent und `CallStyle.forIncomingCall`.
- Audio: `MODE_IN_COMMUNICATION`, `setCommunicationDevice`, Proximity- und WLAN-Lock.

**iOS:**
- **Ausgehend:** `CXStartCallAction` → im `perform` `startCall`. Bei `ringing`
  `reportOutgoingCall(startedConnectingAt:)`, bei `connected` `connectedAt`.
- **Eingehend:** bei `incoming` `reportNewIncomingCall`, falls PushKit das nicht schon getan
  hat. Bei `CXAnswerCallAction` `acceptCall`.
- **Ende:** bei `ended` `reportCall(endedAt:reason:)`. Gründe: `remoteHangup` →
  `.remoteEnded`, `noAnswer`/`missed` → `.unanswered`, `answeredElsewhere` →
  `.answeredElsewhere`, `failed` → `.failed`.

**Desktop:** Anrufansicht im Hauptfenster, eingehende Anrufe als Leiste mit Klingelton,
Tray bzw. Menüleiste damit es klingeln kann.

**macOS, Dialog „lokales Netzwerk“:** macOS fragt „Darf „Wolkenfunk“ nach Geräten in lokalen
Netzwerken suchen?“, sobald die App ein Gerät im eigenen Netz anspricht, und sperrt den Zugriff
bis zur Antwort. Der Text unter der Frage kommt aus `NSLocalNetworkUsageDescription`
(`mac.extendInfo` in `desktop/package.json`).
- **Was zählt:** ein anderer Rechner im selben Subnetz, eine Adresse aus 169.254.0.0/16,
  Multicast und Broadcast. Der Router (auch als DNS-Server) und alles hinter ihm zählen nicht.
- **Anrufe über den Signaling-Server brauchen die Freigabe nicht:** Ton und Bild laufen über den
  Server. Gemessen mit „Nicht erlauben“ (Schalter unter Systemeinstellungen → Datenschutz &
  Sicherheit → Lokales Netzwerk aus): Der Anruf verbindet wie sonst.
- **Gebraucht wird sie,** wenn Nextcloud, Signaling- oder TURN-Server oder die Gegenstelle selbst
  im eigenen Subnetz stehen (Server zu Hause). Ohne Freigabe erreicht die App sie nicht.
- **Offen:** In einem Test erschien der Dialog beim ersten Anruf, obwohl kein Ziel im eigenen
  Netz beteiligt war. In neun weiteren Anrufen ließ sich das nicht wiederholen, auch nicht mit
  einer Kopie der App, die macOS noch nie gefragt hatte. Ausgeschlossen sind als Auslöser die
  Kandidaten von Schnittstellen ohne Router (169.254.x.x, sie scheitern am Routing), der Start
  von Mikrofon und Wiedergabe und DNS.
- **Messen:** `tcpdump -i pktap -k INPD` zeigt je Paket den Prozess. Vor der Antwort schreibt
  macOS „Got local network blocked notification“ ins Log, danach nicht mehr; bei „Nicht erlauben“
  bleibt für TCP die Kernel-Zeile „tcp drop outgoing … reason: NECP“.

**Windows, Dialog der Firewall:** Beim ersten Anruf fragt die Windows-Firewall „Möchten Sie
öffentlichen und privaten Netzwerken den Zugriff auf diese App gestatten?“. Der Dialog liegt über
der Anrufansicht und hat den Fokus: Tastenkürzel wie Auflegen gehen an ihn, solange er offen ist.
- **Anrufe brauchen die Freigabe nicht:** Die Frage gilt eingehenden Verbindungen, Ton und Bild
  laufen über den Server. Gemessen am 2026-11-30 mit 0.6.16 unter Windows 11 23H2: Der Dialog
  blieb den ganzen Anruf über offen, der Ton kam in beide Richtungen an.
- „Abbrechen“ legt für die App eine Regel an, die eingehende Verbindungen sperrt.
- **Offen:** was die Frage auslöst und ob sie sich vermeiden lässt.

## Tests

- **Bot-Gegenstelle:** `talk-cli call …` (Feature `call-bot`) ruft an, nimmt an, sendet
  einen Ton und prüft, ob Ton ankommt.
  - Video: `--video` schaltet die Fake-Kamera von Chrome zu (`--video-after N`,
    `--video-off-after N`).
  - `--expect-video` verlangt angekommene Bilder.
  - Das Log zeigt „Video von …: an/aus“ für die Gegenseite.
  - Bildschirm: `--screen` teilt einen Fake-Bildschirm (Canvas 1920×1080, bewegt).
    Steuerung mit `--screen-after N`, `--screen-off-after N` und
    `--screen-again-after N`.
  - `--expect-screen` verlangt einen empfangenen Bildschirm. Das Log zeigt „Bildschirme der
    anderen: …“.
- **Testräume:**
  - **1:1 Bot A ↔ Bot B:** `CALL_TEST_ROOM_TOKEN` in `.env`. Klingeln ist erlaubt.
  - **Gruppe** im Testraum (`TEST_ROOM_TOKEN`) **nur mit `silent=true`**.
- Nach jedem Test muss `GET call/{token}` leer sein.
