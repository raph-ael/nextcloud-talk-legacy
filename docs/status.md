# Status, Online-Punkt und „Als ungelesen markieren“

Wer gerade da ist, was die anderen machen, und die eigene Statusmeldung. Dieser Vertrag gilt für alle Plattformen. Grundlage ist der Benutzerstatus von Nextcloud, er gilt also auch in Talk-Web. Aufbau und Ablauf folgen Signals „Info“. Einen Online-Punkt hat Signal nicht.

## Zeichen am Avatar

| `kind` | Zeichen unten rechts | `label` |
|---|---|---|
| `online` | grüner Punkt | „Online“ |
| `away` | gelber Ring | „Abwesend“ |
| `busy` | roter Punkt mit weißem Strich | „Beschäftigt“ |
| `dnd` | Mond wie am eigenen Avatar | „Nicht stören“ |
| `offline` | keins | leer |

- Farben in Hell und Dunkel gleich: grün `#2fa84f`, gelb `#e09b00`, rot `#d93a2b`. Bei „Nicht stören“ hat der Kreis die Textfarbe und der Mond die Hintergrundfarbe.
- Größe: 8 bei kleinen Avataren, 10 ab 30, 12 ab 40, 16 ab 64. Der Mond ist 3 größer. Rundherum ein Spalt von 2, am Desktop aus dem Bild ausgeschnitten.
- Für Screenreader ist das Zeichen ein Bild mit dem `label`.
- `status == null` heißt unbekannt: Gruppe, KI-Agent, Liste aus dem Zwischenspeicher oder keine Verbindung. Dann gibt es weder Zeichen noch Text. Das entscheidet der Kern.

## Wo es steht

| Ort | Zeichen | Text |
|---|---|---|
| Chatliste (Einzelchats) | ja | keiner |
| Kopf des Einzelchats | ja | `line`, z. B. „Online · 🏡 Homeoffice“. Ohne Verbindung steht dort „Keine Verbindung“. |
| Chat-Info | ja | `line` unter dem Namen |
| Gruppenmitglieder | ja, außer bei „Du“ | `text` als zweite Zeile |
| „Neue Nachricht“, „Mitglieder hinzufügen“ | ja | `text`, sonst `subline` |

Im Anruf, an Nachrichten und in der Erwähnungsliste steht kein Zeichen.

## Seite „Status“

Einstellungen, erste Zeile: **„Status“** mit Smiley, rechts gedämpft `text`, sonst bei `invisible` „Offline angezeigt“. Sie fehlt ohne `supported`.

**Meldung:**
- Eine Zeile: links das Emoji (leer ein Smiley, Label „Emoji wählen“), das Feld „Was machst du gerade?“, rechts ein Kreuz, das beides leert. Höchstens 80 Zeichen; ab der Hälfte steht daneben, wie viele noch gehen.
- Darunter die Vorschläge (`statusPresets()`). Antippen füllt Emoji, Text und Ende aus und speichert nicht.
- „Löschen“: „Nie“, „Nach 15 Minuten“, „Nach 30 Minuten“, „Nach 1 Stunde“, „Nach 4 Stunden“, „Heute um Mitternacht“, „Am Ende der Woche“ (Sonntag, Mitternacht). Das Ende rechnet die Plattform in Ortszeit aus. Ohne Auswahl behält eine geänderte Meldung ihr Ende; es steht dann als „Um 14:30“, „Um Mitternacht“ oder „Am 12.12. um 14:30“ da.
- „Speichern“ (iOS: oben rechts in der Leiste) ist aus, solange sich nichts geändert hat. Leer gespeichert löscht die Meldung. Danach der Toast „Status gespeichert“ bzw. „Status gelöscht“.
- `byServer` gesetzt: Die Meldung ist die des Servers („In einem Anruf“). Die Felder bleiben leer.

**Hinweise unter der Meldung** (iOS: direkt unter dem Textfeld):
| Wenn | Text |
|---|---|
| `end == dnd` | „Die Meldung wird gelöscht, wenn „Nicht stören“ endet.“ Die Auswahl „Löschen“ fehlt. |
| `end == none` | keiner, die Auswahl fehlt |
| geändert, `kind == dnd` und `byServer == hours` | „Speichern beendet „Nicht stören“ bis zum nächsten Feierabend.“ |
| geändert und `byServer == absence` | „Speichern beendet „Nicht stören“ und die Abwesenheit, die andere als deinen Status sehen.“ |

**Sichtbarkeit:**
- `stuck`: „Du stehst fest auf „Beschäftigt““ bzw. „Abwesend“, darunter „In Nextcloud eingestellt oder nach einem Anruf stehen geblieben“, Knopf „Zurücksetzen“ (`setInvisible(false)`).
- Schalter **„Als offline anzeigen“** (`kind == invisible`): „Andere sehen nicht, dass du online bist. Benachrichtigungen kommen weiter“. Bei „Nicht stören“: „Beendet „Nicht stören“. Andere sehen nicht, dass du online bist“.
- Hinweis: „Sonst sehen andere einen grünen Punkt, solange du am Rechner bist oder die App am Handy offen ist. Deine Statusmeldung sehen sie immer.“
- Auf der Seite „Nicht stören“ steht bei `invisible` zusätzlich „„Als offline anzeigen“ endet damit.“ Der Server kennt nur einen Status auf einmal.

## Wann man online ist

Die Plattform sagt es mit `setPresence`, für alle angemeldeten Konten. Der Kern meldet es dem Server sofort und dann alle 5 Minuten.

| Wert | Wann |
|---|---|
| `active` | Handy: die App ist vorn. Desktop: jemand benutzt den Rechner, auch bei verstecktem Fenster, oder es läuft ein Anruf. |
| `idle` | Desktop: 10 Minuten ohne Eingabe oder Bildschirm gesperrt |
| `gone` | Handy: die App ist im Hintergrund |

- Ohne `setPresence` meldet der Kern nichts. Ein Push, der die App weckt, macht also niemanden online. Auf Android auch kein Anruf, dessen Klingel-Bildschirm nach vorn kommt, solange ihn niemand annimmt.
- **Verzug am Server:** „Online“ verfällt nach 15 Minuten. „Abwesend“ übernimmt er erst, wenn das letzte „Online“ 7 Minuten alt ist (vor Nextcloud 35: 15 Minuten).
- **Linux:** COSMIC verrät keine Leerlaufzeit. Dort ist man online, solange der Rechner wach und nicht gesperrt ist.
- „Online“ unterdrückt keinen Push, das tut nur „Nicht stören“.

## „Als ungelesen markieren“

- Im Chat-Menü an erster Stelle, wenn nichts ungelesen ist; sonst „Als gelesen markieren“. Auf iOS auch beim Wischen nach rechts, zusammen mit dem Favoriten.
- `markedUnread`: ein Kreis ohne Zahl (Label „Als ungelesen markiert“). Stumme Chats grau wie sonst. Keine Ungelesen-Linie, keine Zahl am Pfeil, keine Benachrichtigung. Der Chat zählt im Ordner „Ungelesen“ und am App-Symbol.
- **Offener Chat am Desktop:** Er bleibt ungelesen, bis man ihn neu öffnet, anklickt, etwas schreibt oder etwas Neues kommt.
- **Offener Chat auf Android,** der woanders markiert wird: genauso. Auf iOS bleibt er ungelesen, bis man ans Ende scrollt oder die App wieder nach vorn kommt.
- **Am Server** geht die Lesemarke um eine Nachricht zurück. Talk-Web zeigt deshalb eine 1. Ein Gerät, das den Chat schon gelesen kannte, erkennt die zurückgesetzte Marke (`read_high`). Ein neues Gerät erkennt es nur unter einer eigenen Nachricht, sonst zeigt es die 1.
- Zählt die letzte Nachricht nicht (Transkript, Teil eines Anrufs, Systemmeldung), setzt der Kern die Marke vor die letzte, die zählt.
- **Häkchen der anderen:** In der offiziellen App verliert die andere Person das „Gelesen“ der letzten Nachricht. Wolkenfunk nimmt ein gezeigtes Häkchen nicht zurück.

## Kern-Vertrag

| Aufruf | Wirkung |
|---|---|
| `RoomView.status`, `MemberView.status`, `UserView.status` | `{ kind, label, text, line }` oder `null` |
| `ownStatus()` | `{ supported, kind, icon, message, text, clearAt, stuck, byServer, end }`, ohne Netz. Änderungen: `statusChanged` |
| `statusPresets()` | `{ icon, message, end }[]`: die Vorlagen des Servers in der Sprache des Benutzers, dann „Frei für Chats“ und „Mache eine Pause“ |
| `setStatus(icon, message, clearAt)` | `clearAt` gilt nur bei `end == free` |
| `setInvisible(on)` | |
| `setPresence("active" \| "idle" \| "gone")` | |
| `markRoomUnread(token)` | |

Änderungen geben `null` oder einen deutschen Text zurück. Der Status der anderen kommt mit jedem Abruf der Chatliste, also nach höchstens 10 Sekunden; der eigene mit jedem vollständigen Abruf.

**Meldung und „Nicht stören“:** Bei `clearAt` löscht der Server Meldung und Status zusammen. Deshalb übernimmt eine Meldung das Ende von „Nicht stören“ und bekommt ohne dieses Ende gar keins. Einen Status, den der Server gesetzt hat, nimmt der Kern vorher mit `revert` zurück, sonst fände der Server ihn nicht wieder und „Nicht stören“ bliebe für immer an.

## Prüfen

- Demo-Server: `curl -d user=lena -d status=away -d icon=🌴 -d message=Urlaub http://127.0.0.1:8098/demo/person`, gemeldete Heartbeats unter `/demo/heartbeats`.
- `talk-cli --account b status [set --icon 🏡 --text … --minutes 30 | clear | invisible | visible | active | idle]`, ohne Angabe nur der Stand. `talk-cli --account b unread <token>`.
