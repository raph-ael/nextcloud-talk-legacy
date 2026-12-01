# Verbindungsanzeige

Ein kurzer Aussetzer ist kein Fehler. Die App zeigt dann nur einen kleinen Ladekreis in der Kopfzeile. Erst wenn die Verbindung wirklich weg ist, steht dort grau „Keine Verbindung“. Einen Balken gibt es nicht. Dieser Vertrag legt fest, was auf allen Plattformen gleich ist.

## Drei Zustände

Der Kern meldet den Zustand je Konto als `connection { state }` und beantwortet ihn jederzeit mit `connectionState()`. Das Ereignis kommt nur bei einem Wechsel.

| Zustand | Bedeutung | Anzeige |
|---|---|---|
| `online` | Der letzte Abruf wurde beantwortet. | nichts |
| `connecting` | Die Sitzung ist gestartet und hat noch keine Antwort, oder ein Abruf ist gerade fehlgeschlagen und der Kern versucht es neu. | Ladekreis |
| `offline` | Auch die Neuversuche sind fehlgeschlagen. | „Keine Verbindung“, in der Chatliste mit Ladekreis |

Eine Sitzung beginnt als `connecting`. Dafür kommt kein Ereignis: Die Plattform setzt den Anfangswert selbst oder fragt `connectionState()`.

### Wie der Kern wechselt
- **Ein Abruf bekommt keine Antwort** (kein Netz, Zeitüberschreitung, DNS, TLS): `online` wird zu `connecting`.
  - Der Kern holt die Chatliste nach 0,1 s neu, danach nach 0,5 s, 1 s, 2 s und 4 s, dann alle 5 s, bis der Server antwortet. Hängt ein Neuversuch 10 s lang, baut der Kern für den nächsten neue Verbindungen auf. Der erste Neuversuch kommt so früh, damit eine Verbindung, die im Hintergrund gestorben ist, ersetzt ist, bevor die Anzeige erscheint.
  - Scheitert ein Neuversuch später als 3 s nach dem ersten Fehler oder sind 8 s ohne Antwort vergangen, wird daraus `offline`. Ohne Netz sind das etwa 3,6 s.
- **Ein Abruf wird beantwortet:** `online`, aus jedem Zustand.
- **`networkChanged()`** löst sofort einen Neuversuch aus. Aus `offline` wird dabei nicht erst `connecting`: Der Zustand bleibt stehen, bis eine Antwort kommt. So flackert die Anzeige nicht, wenn das Gerät ein Netz meldet, das den Server nicht erreicht.
  - Ist gerade nichts gescheitert, holt der Kern die Chatliste trotzdem sofort. Die Plattform braucht dafür keinen eigenen Abruf.
  - Die Abfrage eines offenen Chats, die nach einem Fehler pausiert (bis zu 30 s), versucht es sofort wieder. Ohne das stand ein offener Chat nach dem Stromsparmodus bis zu 30 s auf dem alten Stand (gemessen: 18,9 s).
  - **Nach einer Pause:** Hat der Server länger als 20 s nicht geantwortet (nach der Wanduhr, die App kann geschlafen haben), gelten die gehaltenen Verbindungen als verdächtig. Der Kern baut dann neue auf, und die Abfragen der offenen Chats beginnen neu, ohne eine Nachricht zu verlieren oder zu wiederholen. Sonst kann eine Abfrage bis zu 45 s auf einer Verbindung hängen, die unterwegs still gestorben ist (aus dem Code abgeleitet, nicht gemessen). Im laufenden Betrieb antwortet allein die Chatliste alle 10 s, dort passiert also nichts. Dasselbe prüfen `openChat` und ein Chat-Push.
- **`networkLost()`** heißt: Das Gerät hat gar kein Netz. Der Kern meldet sofort `connecting` und versucht es wie nach einem gescheiterten Abruf. Antwortet 3 s lang nichts, wird daraus `offline`. Ohne diesen Aufruf fällt der Ausfall erst auf, wenn ein Abruf scheitert, und das kann auf einer alten Verbindung bis zu 30 s dauern.
- Eine Fehlerantwort des Servers (500, Wartung) ändert den Zustand nicht. Ausnahme ist der Start: Liefert er nur Fehler, zählt das wie „keine Antwort“.
- Der Kern meldet `online` nie ohne Chatliste: Er trägt erst die Liste ein (`roomsChanged`) und meldet dann `online`, beim Start wie bei jedem Neuversuch. Antwortet ein anderer Abruf früher, bleibt der Zustand stehen, bis die Liste da ist. Eine leere Liste bei `online` heißt also wirklich „keine Chats“.
- Kommt in den ersten 8 s nach dem Start gar keine Antwort, meldet er `offline`.

### Die erste Chatliste
Solange ein Konto noch keine Chatliste hat (weder vom Server noch aus dem Cache), läuft immer nur ein Abruf der Liste. Jeder weitere wartet, bis der erste eingetragen ist, und fragt dann nur noch nach dem, was sich seither geändert hat.

- **Warum:** Nextcloud Talk legt die Standard-Chats eines neuen Kontos („Notizen an mich“, die Beispiel-Unterhaltung „Los geht's!“) beim ersten Abruf der Liste an. Es prüft dabei ohne Sperre, ob es sie schon gibt. Zwei Abrufe zur selben Zeit legen beide an, das Konto hat sie dann doppelt.
- **Wie es dazu kam:** Der Start der Sitzung holt die Liste. Kommt in diesem Moment das Fenster nach vorn (nach der Anmeldung im Browser ist das die Regel), holt `networkChanged()` sie auch.
- Sobald eine Liste da ist, dürfen sich Abrufe wieder überschneiden. Ein Neuversuch wartet so nie hinter einem Abruf, der hängt.
- Chats, die schon doppelt sind, bleiben es. Sie lassen sich wie jeder Chat löschen.

### Was die Plattform beisteuert
- `networkChanged()` bei jedem Netzwechsel und immer, wenn die App in den Vordergrund kommt. Nach dem Aufwachen sind offene Verbindungen oft tot; der Abruf zeigt das sofort, und der Neuversuch läuft, bevor jemand etwas sieht.
- `networkLost()`, wenn das System meldet, dass kein Netz mehr da ist (Flugmodus, WLAN aus ohne Mobilfunk). Nicht bei einem Wechsel von einem Netz ins andere. Der Aufruf fasst Anrufe und Postausgang nicht an.
- Den Zustand je Konto merken. Beim Kontowechsel zeigt die Anzeige den Zustand des neuen Kontos.

## Anzeige

### Chatliste
- `connecting`: ein Ladekreis neben dem Titel „Chats“. Der Titel bleibt dabei an seinem Platz. Unter iOS 26 steht „Chats“ klein in der Kopfzeile (docs/folders.md, „Hintergrund der Leiste und der Kopf beim Scrollen“), der Ladekreis hängt rechts daran; iOS 17 und 18 behalten den großen Titel.
- `offline`: Ladekreis und daneben „Keine Verbindung“ in der gedämpften Textfarbe, als zweite Zeile unter dem Titel oder an der Stelle, die die Kopfzeile der Plattform dafür hat.

### Chat
- `connecting`: ein Ladekreis neben dem Namen.
- `offline`: „Keine Verbindung“ in der gedämpften Textfarbe unter dem Namen, ohne Ladekreis. Eine Beschreibungszeile, die dort sonst steht, weicht solange.

### Leere Chatliste
- `connecting`: ein Ladekreis in der Mitte, in der Größe, die die Plattform sonst für ladende Inhalte nutzt. Die Liste lädt noch. Der Ladekreis in der Kopfzeile entfällt solange, es steht nie zweimal derselbe da.
- `online`: „Noch keine Chats“.
- `offline`: nichts in der Mitte. Die Kopfzeile sagt, was los ist.

### Regeln für alle
- Der Ladekreis in der Kopfzeile ist klein (14 bis 16 Punkte) und dünn. Jeder Ladekreis hier hat die gedämpfte Textfarbe, nicht die Akzentfarbe.
- Er blendet erst ein, wenn der Zustand 500 ms angehalten hat, auch der in der leeren Liste. Kürzere Phasen bleiben unsichtbar. Das Ausblenden geht sofort.
- Kopfzeile und Liste springen nicht: Der Platz für Ladekreis und Text ist reserviert oder liegt so, dass nichts verrutscht.
- Für Vorlesefunktionen heißt der Ladekreis „Verbinde …“.
- Farben kommen aus den vorhandenen Tönen des Designs, hell und dunkel.

## Was unverändert bleibt
- Eine Nachricht im Postausgang zeigt „Wartet auf Netz“, sobald ihr eigener Versuch gescheitert ist. Nachrichten dahinter zeigen es erst bei `offline`.
- Fehlertexte in Dialogen und Hinweisen („Keine Verbindung“ beim Suchen, bei Reaktionen, in den Gruppeneinstellungen).
- Die Echtzeit-Verbindung (notify_push) hat keine eigene Anzeige. Sie verbindet sich still neu.

## Zu prüfen
- [ ] Aussetzer von 2 s: nur der Ladekreis, kein Text.
- [ ] 15 s ohne Server: „Keine Verbindung“, danach wieder nichts.
- [ ] App nach einigen Minuten im Hintergrund öffnen: höchstens kurz der Ladekreis.
- [ ] Flugmodus an und aus.
- [ ] Zwei Konten, eines ohne Verbindung: Jedes zeigt seinen Zustand.
- [ ] Erster Start nach der Anmeldung: Ladekreis in der leeren Liste, nie „Noch keine Chats“.
- [ ] Hell und dunkel.
