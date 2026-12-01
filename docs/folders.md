# Chat-Ordner über der Chatliste

Über der Chatliste steht eine Leiste mit Ordnern. Jeder Ordner zeigt eine Auswahl der Chats und trägt einen Zähler für das, was darin neu ist. „Alle Chats“ zeigt immer alles. In der Liste lässt sich nichts einklappen.

**Eine Ausnahme:** Die kompakte Ansicht am Desktop hat keine Leiste. Dort stehen die Ordner als einklappbare Abschnitte untereinander in der Liste (unten „Kompakte Ansicht am Desktop“).

Das Vorbild ist Signal (Android, iOS, Desktop). Wir haben das Verhalten nachgebaut, keinen Code übernommen. Wo wir abweichen, steht unten unter „Unterschiede zu Signal“.

**Warum:** Bis 0.6.16 hatte die Liste einklappbare Abschnitte. Ein eingeklappter Abschnitt war leer und zeigte nur eine Zahl im Kopf; so gingen Nachrichten unter. Der Zustand der Kategorien lag zudem auf dem Server und galt damit auf allen Geräten.

**Wer was kann:** Alle Plattformen zeigen die Leiste, haben die Menüs und die Seite „Chat-Ordner“. Die Abschnitte der kompakten Ansicht gibt es nur am Desktop.

## Die Ordner

| Ordner | `id` und `kind` | Inhalt |
|---|---|---|
| „Alle Chats“ | `all` | alle nicht archivierten Chats. Immer da, immer vorn. |
| „Ungelesen“ | `unread` | Chats mit ungelesenen Nachrichten, auch die auf „Aus“ |
| „Direktchats“ | `direct` | Einzelchat (`roomType` 1), Talk-Updates (4), ehemaliger Einzelchat (5), Notizen an mich (6); ohne KI-Agenten |
| „Gruppen“ | `groups` | alle anderen (2 Gruppe, 3 öffentlich) |
| „KI-Agenten“ | `agents` | Einzelchats mit KI-Agenten (unten „KI-Agenten“) |
| eigener Ordner | `id` vom Server, `kind` `custom` | die Chats, die man hineinlegt |

- Ein Chat kann in mehreren Ordnern stehen.
- Archivierte Chats stehen in keinem Ordner. Sie erscheinen nur in der Suche.
- **Die vier mittleren füllen sich selbst.** Man schaltet sie je Gerät und Konto ein oder aus (`set_folder_enabled`). Ausgeschaltet heißen sie auf der Seite „Chat-Ordner“ „Vorgeschlagene Ordner“. Ohne Zutun sind „Direktchats“, „Gruppen“ und „KI-Agenten“ an, „Ungelesen“ ist aus.
- **Ein eigener Ordner ist in Talk eine Kategorie** (Feature `conversation-tags`, Talk nennt sie „Tags“). Er liegt auf dem Server und gilt damit auf allen Geräten und in Talk im Browser. Wer vor der Umstellung Kategorien hatte, hat sie jetzt als Ordner.

**Reihenfolge der Leiste:** „Alle Chats“, dann die eingeschalteten selbstfüllenden Ordner in der Reihenfolge der Tabelle, dann die eigenen Ordner in der Reihenfolge vom Server.

## Server (spreed ≥ 24, `/ocs/v2.php/apps/spreed/api/v4`)

| Aufruf | Zweck |
|---|---|
| `GET /tags` | Alle Einträge `{id, name, sortOrder, collapsed, type}`. `type` ist `favorites`, `other` oder `custom`. Nur `custom` sind Ordner. Die beiden eingebauten Einträge legt der Server selbst an; wir zeigen sie nicht. |
| `POST /tags {name}` | Anlegen. 400 `error: name` heißt leer, über 250 Zeichen oder schon vergeben; 400 `error: limit` heißt mehr als 100. |
| `PUT /tags/{id} {name}`, `DELETE /tags/{id}` | Umbenennen bzw. Löschen. Beim Löschen verlieren alle Chats diesen Ordner. |
| `PUT /tags/reorder {orderedIds}` | Neue Reihenfolge aller Einträge, die eingebauten eingeschlossen. |
| `POST /room/{token}/tags {tagIds}` | Ersetzt die Ordner eines Chats (höchstens 20). Jeder Raum liefert `tagIds`. |

`collapsed` und `PUT /tags/{id}/collapsed` gehören zu den Abschnitten von Talk im Browser. Wir lesen und schreiben den Wert nicht.

## Kern

### `folders()` → `FolderView[]`, die Leiste

| Feld | Inhalt |
|---|---|
| `id` | für `folder_rooms` und die Menüs |
| `kind` | `all`, `unread`, `direct`, `groups`, `agents` oder `custom` |
| `name` | „Alle Chats“, „Ungelesen“, „Direktchats“, „Gruppen“, „KI-Agenten“ oder der Name |
| `hint` | nur für die Seite „Chat-Ordner“ (unten) |
| `enabled` | hier immer `true` |
| `chats` | Zahl der Chats im Ordner |
| `unread`, `unreadQuiet`, `unreadMention`, `hasCall` | der Zähler (nächster Abschnitt) |

- „KI-Agenten“ fehlt, solange es keinen Agenten gibt. „Ungelesen“ und eigene Ordner stehen auch leer in der Leiste.
- **Hat die Liste nur einen Eintrag, zeigt die Plattform keine Leiste.**

### Der Zähler eines Ordners

Der Kern rechnet über alle Chats des Ordners:

| Feld | Inhalt |
|---|---|
| `unread` | Summe der ungelesenen Nachrichten. Chats auf „Aus“ zählen nicht. |
| `unreadQuiet` | Kein Chat des Ordners zählt für den Badge am App-Symbol (`badge()`, docs/settings.md „Stummgeschaltete Chats“): Alle ungelesenen stehen auf „Nur Erwähnungen“ und haben keine Erwähnung. Die Zahl ist dann grau, wie an der Chat-Zeile. |
| `unreadMention` | In einem Chat steht eine ungelesene Erwähnung. Chats auf „Aus“ zählen nicht. |
| `hasCall` | In einem Chat läuft ein Anruf. |

Jeder Ordner hat den Zähler, auch „Alle Chats“ und der gerade gewählte.

### `folder_rooms(folder, query, active_token)` → `SectionView[]`, die Liste

`SectionView` hat `id`, `title` und `rooms`.

- **Favoriten zuerst.** Hat der Ordner Favoriten und andere Chats, kommen zwei Teile: `favorites` mit dem Titel „Favoriten“, dann `chats` mit dem Titel „Chats“.
- **Nur ein Teil:** `title` ist leer, die Plattform zeigt keinen Titel.
- **Leerer Ordner:** eine leere Liste (Darstellung unten).
- **Unbekannter Ordner** (zum Beispiel auf einem anderen Gerät gelöscht): Es kommen alle Chats. Die Plattform merkt es an `folders()` und wählt „Alle Chats“.
- **`active_token`** ist der offene Chat, sonst `null`. „Ungelesen“ behält ihn in der Liste, solange er offen ist. Sonst verschwände er beim Lesen.
- **Suche** (`query` nicht leer): Der Ordner spielt keine Rolle, gesucht wird in allen Chats, ohne Rücksicht auf Groß- und Kleinschreibung und Akzente.
  - Die Treffer stehen in einem Teil `chats` ohne Titel.
  - Passt der Name eines archivierten Chats, steht er am Ende in einem Teil `archived` mit dem Titel „Archiviert“.
  - Unter den Chats stehen die Treffer in den Nachrichten (docs/search.md).
- Der Schlüssel einer Zeile ist `teilId:token`.

### Selbstfüllende Ordner ein- und ausschalten

- `folder_settings()` → `FolderView[]` für die Seite „Chat-Ordner“: wie `folders()`, aber mit allen vier selbstfüllenden Ordnern. `enabled` sagt, ob einer in der Leiste steht. `hint` ist die Zeile unter dem Namen:
  | Ordner | `hint` |
  |---|---|
  | „Ungelesen“ | „Chats mit ungelesenen Nachrichten“ |
  | „Direktchats“ | „Nur Direktchats“ |
  | „Gruppen“ | „Nur Gruppenchats“ |
  | „KI-Agenten“ | „Einzelchats mit KI-Agenten“ |
- `set_folder_enabled(id, on)`: gilt nur auf diesem Gerät und Konto (Cache-Meta `folders_builtin`). Der Server hat dafür kein Feld.

### Eigene Ordner

Nur bei `folders_supported()` (der Server kennt `conversation-tags`). Sonst gibt es nur „Alle Chats“ und die selbstfüllenden Ordner.

| Aufruf | Zweck |
|---|---|
| `create_folder(name, tokens)` | Anlegen mit diesen Chats. Gibt `{id, error}` zurück. |
| `rename_folder(id, name)` | |
| `delete_folder(id)` | Die Chats bleiben. |
| `move_folder(id, offset)` | Einen Platz nach vorn (`-1`) oder nach hinten (`1`), nur unter den eigenen Ordnern. An den Enden passiert nichts. |
| `set_folder_rooms(id, tokens)` | Danach sind genau diese Chats im Ordner. |
| `set_room_folders(token, ids)` | Danach ist der Chat in genau diesen eigenen Ordnern (Chat-Menü). Seine jetzigen stehen in `RoomView.tagIds`. |
| `mark_folder_read(id)` | „Alle als gelesen markieren“, auch für „Alle Chats“ und die selbstfüllenden. Ein Chat nach dem anderen; beim ersten Fehler hört es auf. |

Alle geben `null` oder einen deutschen Fehlertext zurück; den zeigt ihr als Toast. Mögliche Texte: „Name ist leer oder schon vergeben“, „Zu viele Ordner“, „Keine Verbindung“, „Ordner nicht gefunden“, „Speichern fehlgeschlagen“, „Löschen fehlgeschlagen“, „Verschieben fehlgeschlagen“.

### Aktualität

- Der Kern lädt die Ordner beim Start und bei jeder vollen Aktualisierung der Räume.
- Jede Änderung sendet `RoomsChanged`.
- Die Plattformen rufen `folders()` und `folder_rooms` neu auf:
  - bei `RoomsChanged`,
  - wenn sich der gewählte Ordner, der Suchtext oder der offene Chat ändert.

## Darstellung (alle Plattformen)

### Die Leiste

| Punkt | Regel |
|---|---|
| Ort | Zwischen Suchfeld und Chatliste. Sie scrollt nicht mit der Liste weg. |
| Sichtbar | Ab zwei Ordnern. Während einer Suche ist sie ausgeblendet. |
| Viele Ordner | Die Leiste läuft waagerecht, ohne Rollbalken. Der gewählte Ordner wird in den sichtbaren Bereich geholt. |
| Ein Ordner | Eine Pille mit dem Namen, dahinter bei Bedarf Anrufpunkt, „@“ und Zähler. Namen kürzt ihr nicht vor etwa 20 Zeichen. |
| Gewählt | Gefüllter Hintergrund und kräftigere Schrift; die anderen sind ohne Hintergrund und gedämpft. Vorhandene Farben, keine neuen. |
| Tipp | Wählt den Ordner. Die Liste springt nach oben. |
| Tipp auf den gewählten | Die Liste springt nach oben, sonst nichts. |
| Wischen | Kein Wischen zwischen Ordnern. |
| Gemerkt wird nichts | Nach dem App-Start und nach einem Kontowechsel ist „Alle Chats“ gewählt. Die Wahl steht nur im Arbeitsspeicher. Android hält sie im gesicherten Zustand der Ansicht: Sie übersteht Drehen, Design-Wechsel und einen vom System im Hintergrund beendeten Prozess, nicht aber das Beenden der App. |
| Gewählter Ordner verschwindet | „Alle Chats“ wählen (gelöscht, ausgeschaltet, kein Agent mehr). |

**Hintergrund der Leiste und der Kopf beim Scrollen.** Kopf und Leiste wirken als eine Fläche; zwischen ihnen gibt es keine Linie und keinen Schatten.
| Plattform | Regel |
|---|---|
| Android | Steht die Liste am Anfang, haben Titelleiste, Statusleiste und Ordnerleiste die Hintergrundfarbe. Kann die Liste nach oben scrollen, bekommen alle drei zusammen die Farbe `chip`, überblendet in 200 ms; es zählt nur der Wechsel, nicht jeder Pixel. Die gewählte Pille trägt die Gegenfarbe (oben `chip`, gescrollt die Hintergrundfarbe) und blendet mit. Bei reduzierter Bewegung ohne Überblenden. Der Kopf verhält sich auf allen Listen-Seiten so (Einstellungen, Chat-Ordner, Neue Nachricht, Gruppeninfo), nicht im Chat und nicht in der Medien-Vorschau. Steht ein Suchfeld fest über der Liste, färbt sich sein Streifen mit dem Kopf; das Feld und die Chips gewählter Personen tragen wie die gewählte Pille die Gegenfarbe. |
| iOS ab 26 | Die Leiste hat keinen Hintergrund über die Breite. Die Pillen liegen zusammen in einer Glas-Kapsel (außen 16 pt seitlich, 4 pt oben, 8 pt unten) und laufen bei vielen Ordnern in ihr. Die Leiste gehört zum oberen Rand der Liste: Der weiche Verlauf des Kopfs reicht bis unter sie. Die gewählte Pille hat eine durchscheinende Füllung. Der Titel „Chats“ steht klein in der Kopfzeile, wie bei Signal: Ein großer Titel würde unter dem weichen Rand blass. Die Verbindungsanzeige steht am kleinen Titel (docs/connection.md). |
| iOS 17 und 18 | Deckende Leiste in der Hintergrundfarbe unter dem Kopf, Pillen frei. |
| Desktop | Die Leiste steht in der Seitenleiste und hat deren Fläche. |

**Zeichen am Ordner**, in dieser Reihenfolge und nur bei Bedarf. Es sind die Teile der Chat-Zeile, ohne neue Farben oder Größen:
| Zeichen | Wann |
|---|---|
| grüner Anrufpunkt | `hasCall` |
| „@“-Schild in `accent` | `unreadMention` |
| Zähler | `unread > 0`, über 99 als „99+“. In `accent`, bei `unreadQuiet` grau wie an einem leisen Chat. |

### Die Liste

- Die Titel „Favoriten“, „Chats“ und „Archiviert“ sind schlichter Text im Stil der bisherigen Köpfe: kein Chevron, kein Zähler, nicht anklickbar.
- Die Zeilen bleiben unverändert.
- **Leerer Ordner:** in der Mitte „Keine Chats in diesem Ordner“, bei „Ungelesen“ „Keine ungelesenen Chats“. Darunter ein Knopf: bei einem eigenen Ordner „Ordner bearbeiten“ (öffnet ihn zum Bearbeiten), sonst „Ordner-Einstellungen“ (öffnet die Seite „Chat-Ordner“).

### Menü eines Ordners

Langer Druck auf den Ordner, am Desktop Rechtsklick:

| Eintrag | Wann | Was |
|---|---|---|
| „Alle als gelesen markieren“ | wenn im Ordner etwas ungelesen ist | `mark_folder_read(id)` |
| „Ordner bearbeiten“ | eigener Ordner | öffnet ihn zum Bearbeiten |
| „Ordner-Einstellungen“ | alle anderen | öffnet die Seite „Chat-Ordner“ |

„Etwas ungelesen“ heißt: Ein Chat des Ordners hat ungelesene Nachrichten, auch einer auf „Aus“. Die Plattform sieht es an den Zeilen von `folder_rooms` oder fragt den Kern einfach: Der Aufruf schadet auch dann nicht, wenn nichts ungelesen ist.

### Chat-Menü (docs/settings.md)

- **„Zu Ordner hinzufügen“** (bisher „Kategorie“), nur bei `folders_supported()`. Es öffnet das Blatt „Ordner wählen“: die eigenen Ordner mit Haken, unten „Ordner erstellen …“. Ein Tipp setzt oder nimmt den Haken (`set_room_folders`). Es ist das vorhandene Blatt mit neuen Texten. Am Desktop und am iPhone ist es wie bisher ein Untermenü; „Ordner wählen“ ist dort nur der Name für Bildschirmleser.
- **„Aus Ordner entfernen“**, nur solange ein eigener Ordner gewählt ist und der Chat darin steht: `set_room_folders` mit den `tagIds` ohne diesen Ordner.

### Seite „Chat-Ordner“ in den Einstellungen

Einstieg: Zeile „Chat-Ordner“ unter „Darstellung“, dort wo bisher „Gruppen und Direktchats trennen“ stand. Am Desktop ersetzt sie die Seite „Kategorien“.

Oben ein Satz: „Ordne deine Chats in Ordner und wechsle über der Chatliste zwischen ihnen.“

**„Ordner“** (aus `folder_settings()`, alles mit `enabled`):
- „Ordner erstellen“ als erste Zeile, nur bei `folders_supported()`. Erst der Name („Name des Ordners“), dann „Chats auswählen“, dann `create_folder`.
- „Alle Chats“: ohne Aktion.
- Selbstfüllende Ordner: Name, darunter `hint`. Aktion „Entfernen“ (`set_folder_enabled(id, false)`).
- Eigene Ordner: Name, darunter „N Chats“ bzw. „1 Chat“.
  - Tipp öffnet den Ordner zum Bearbeiten: Name ändern (`rename_folder`), „Chats auswählen“ (`set_folder_rooms`), „Ordner löschen“ in Rot mit der Bestätigung „Diesen Chat-Ordner löschen? Die Chats bleiben erhalten.“ (`delete_folder`).
  - Verschieben mit `move_folder`: am Desktop ↑ und ↓ wie bisher, an den Enden deaktiviert; am Handy so, wie es die Plattform üblich macht (Ziehen oder Pfeile).

**„Vorgeschlagene Ordner“** (alles ohne `enabled`): Name, darunter `hint`, rechts „Hinzufügen“ (`set_folder_enabled(id, true)`). Der Abschnitt fehlt, wenn alle vier an sind.

**„Chats auswählen“:** oben eine Suche, darunter alle nicht archivierten Chats mit Avatar, Name und rundem Häkchen. Es ist dieselbe Auswahl wie bei „Mitglieder hinzufügen“.

**Ohne `folders_supported()`** steht unter der Liste: „Eigene Ordner gibt es ab Nextcloud Talk 24.“

### Barrierefreiheit

- Die Leiste ist eine Reihe von Tabs; der gewählte Ordner trägt den Zustand „ausgewählt“ (`aria-selected`).
- Das Label nennt den Namen und „Ordner“, danach nur bei Bedarf „M ungelesene Nachrichten“ bzw. „1 ungelesene Nachricht“, „Erwähnung“, „laufender Anruf“.
- Beispiel: „Arbeit, Ordner, 7 ungelesene Nachrichten, Erwähnung“.
- Das Menü eines Ordners ist auch ohne langen Druck erreichbar (Aktionen des Bildschirmlesers, am Desktop die Kontextmenü-Taste).
- Die Titel in der Liste sind Überschriften.

## Kompakte Ansicht am Desktop: Abschnitte statt der Leiste

In der kompakten Ansicht (docs/compact-view.md) gibt es keine Leiste. Die Ordner stehen als Abschnitte untereinander in einer Liste, und jeder Abschnitt lässt sich einklappen. Das passt zum Muster der Team-Messenger, dem die kompakte Ansicht folgt. Die Sprechblasen-Ansicht, Android und iOS behalten die Leiste; in den Bindungen für Android und iOS gibt es die beiden Aufrufe nicht.

### `room_sections(query, active_token)` → `SectionView[]`

`SectionView` hat hier zusätzlich `collapsed`, `total` (alle Chats des Abschnitts) und `hasUnread` (ein Chat des Abschnitts hat Ungelesenes, auch einer auf „Aus“ und auch einer, den der eingeklappte Abschnitt nicht zeigt). `folder_rooms` liefert die drei auch, dort ist `collapsed` immer `false`.

**Die Abschnitte**, in dieser Reihenfolge:
| Abschnitt | `id` | Inhalt |
|---|---|---|
| „Favoriten“ | `favorites` | alle Favoriten |
| „KI-Agenten“ | `agents` | Einzelchats mit KI-Agenten |
| eigener Ordner | seine id | die Chats des Ordners, in der Reihenfolge der Leiste |
| „Gruppen“ | `groups` | Gruppen, die oben noch nicht stehen |
| „Direktchats“ | `direct` | Direktchats, die oben noch nicht stehen |
| „Chats“ | `chats` | was in keinem Abschnitt steht |

**Wer wo steht:**
- Ein Favorit steht unter „Favoriten“ und in seinen eigenen Ordnern, nicht noch einmal unter „Gruppen“, „Direktchats“ oder „Chats“.
- Ein Chat in einem eigenen Ordner steht dort (auch in mehreren), nicht noch einmal unter „Gruppen“, „Direktchats“ oder „Chats“.
- Ein KI-Agent steht unter „KI-Agenten“, dazu unter „Favoriten“ und in seinen eigenen Ordnern.
- **Die Abschnitte folgen der Seite „Chat-Ordner“:** Ist „Gruppen“, „Direktchats“ oder „KI-Agenten“ ausgeschaltet, gibt es den Abschnitt nicht. Seine Chats stehen dann unter „Chats“; ein Agent ohne „KI-Agenten“ zählt als Direktchat. „Ungelesen“ bekommt nie einen Abschnitt.
- Archivierte Chats fehlen, leere Abschnitte ebenso (auch ein leerer eigener Ordner).
- **Nur ein Abschnitt:** `title` ist leer, die Plattform zeigt keinen Kopf, und er ist nie eingeklappt.
- Die Sortierung gilt in jedem Abschnitt.

**Eingeklappt** (`collapsed`): `rooms` enthält nur noch, was nicht untergehen darf:
- Chats mit ungelesenen Nachrichten, außer denen auf „Aus“ (dieselbe Regel wie beim Zähler eines Ordners),
- Chats mit laufendem Anruf,
- den offenen Chat (`active_token`).

Der Kopf trägt deshalb keinen Zähler. Bis 0.6.16 war ein eingeklappter Abschnitt leer und zeigte nur eine Zahl; so gingen Nachrichten unter.

**Suche** (`query` nicht leer): dasselbe Ergebnis wie `folder_rooms`. Nichts ist eingeklappt.

### `toggle_section(id)`

Klappt den Abschnitt ein oder aus und sendet `RoomsChanged`. Der Zustand gilt nur auf diesem Gerät und Konto (Cache-Meta `sections_collapsed`). Am Server ändert sich nichts: Die Handys haben keine Abschnitte, und der Wert `collapsed` am Server gehört Talk im Browser.

### `mark_section_read(id)`

„Alle als gelesen markieren“ am Kopf eines Abschnitts: nur die Chats, die in diesem Abschnitt stehen, auch die, die er eingeklappt nicht zeigt. Anders als `mark_folder_read` lässt es aus, was weiter oben steht: Eine Gruppe unter „Favoriten“ gehört nicht zum Abschnitt „Gruppen“. Rückgabe wie bei `mark_folder_read`.

### Darstellung

| Punkt | Regel |
|---|---|
| Leiste | fehlt in der kompakten Ansicht. |
| Kopf | Titel und Pfeil, im Stil der Titel in der Liste. Der ganze Kopf ist ein Knopf (`aria-expanded`) und ruft `toggle_section(id)`. Kein Zähler. |
| Menü am Kopf | Rechtsklick und Kontextmenü-Taste öffnen das Menü des Ordners mit derselben id (oben „Menü eines Ordners“). „Alle als gelesen markieren“ erscheint bei `hasUnread` und ruft `mark_section_read(id)`: Es geht um die Chats des Abschnitts, nicht um den ganzen Ordner. „Favoriten“ und „Chats“ haben kein Menü. |
| Chat-Menü | „Aus Ordner entfernen“ erscheint an einer Zeile im Abschnitt eines eigenen Ordners und nimmt den Chat aus diesem Ordner. |
| Wechsel der Ansicht | Die Liste lädt neu. Nach dem Wechsel zu „Sprechblasen“ ist „Alle Chats“ gewählt. Beim Ein- und Ausklappen springt die Liste nicht nach oben. |
| Aktualität | `room_sections` neu aufrufen bei `RoomsChanged` und wenn sich der Suchtext oder der offene Chat ändert. |
| Label für Bildschirmleser | Name, bei einem eigenen Ordner „Ordner“; eingeklappt dazu „eingeklappt“ und „N von M Chats sichtbar“ (bei einem Chat „0 von 1 Chat sichtbar“). |

## KI-Agenten

Ein Ordner, der sich selbst füllt: Er enthält die Einzelchats mit KI-Agenten.

**Woran der Kern einen Agenten erkennt:** Talk kennt kein Kennzeichen für Agenten, und die Gruppen eines fremden Kontos sind für normale Konten nicht lesbar. Der Agent weist sich deshalb selbst aus: Sein Konto trägt als Status das Emoji 🤖 (App „Benutzerstatus“ am Server). Der Statustext spielt keine Rolle.
- Der Kern ruft die Chatliste mit `includeStatus=true` ab. Der Server liefert dann je Einzelchat den Status der Gegenseite mit (`statusIcon`), ohne weitere Abfragen.
- `RoomView.isAgent`: Einzelchat (`roomType` 1), dessen Gegenseite 🤖 trägt.
- Jedes Konto kann sich diesen Status selbst setzen. Die Regel ist eine Sortierhilfe, kein Schutz: Ein Mensch mit dem Status 🤖 steht ebenfalls dort.

**Regeln:**
| Punkt | Regel |
|---|---|
| Ohne Agenten | fehlt der Ordner in der Leiste. Auf der Seite „Chat-Ordner“ steht er trotzdem. |
| „Alle Chats“, eigene Ordner, „Ungelesen“ | Ein Agent steht dort wie jeder andere Chat. |
| „Direktchats“ | Dort steht ein Agent nicht. |
| Gruppen | Eine Gruppe mit einem Agenten bleibt eine Gruppe. |

**Wann es sich ändert:** Setzt oder löscht ein Konto den Status, ändert das den Chat am Server nicht. Die Liste erfährt es mit dem nächsten vollständigen Abruf: bei laufender App nach höchstens einer Minute, sonst beim nächsten Start.

**Test:** gegen `talk-demo` mit `curl -d user=lena http://127.0.0.1:8099/demo/agent` (`on=0` nimmt es zurück), danach die Liste neu laden. Am echten Server setzt die Agenten-Attrappe den Status für die Dauer ihres Laufs (`agent/tools/agent-sim.sh`).

## Sortierung

Eine Wahl für die ganze Liste, in den Einstellungen unter „Darstellung“, „Chatliste“ (docs/settings.md).

| Wert | Reihenfolge in jedem Ordner |
|---|---|
| `activity` „Letzte Aktivität“ (Standard) | Favoriten zuerst, dann nach der letzten Aktivität |
| `alphabetical` „Name (A–Z)“ | Favoriten zuerst, dann nach dem Namen, ohne Rücksicht auf Groß- und Kleinschreibung und Akzente (dieselbe Faltung wie die Suche). Bei gleichem Namen entscheidet die letzte Aktivität. |

**Regeln:**
- Die Sortierung gilt in jedem Ordner, unter „Archiviert“ und auch während einer Suche.
- Die Reihenfolge der Ordner selbst ändert sich nicht.
- Eine Reihenfolge von Hand gibt es nicht: Talk kennt keine Position einzelner Chats.

**Speicherort:**
- Talk kennt die Benutzereinstellung `conversations_sort_order`. Der Server meldet sie in den Capabilities unter `config.conversations.sort-order`, und Talk-Web liest sie ebenfalls.
- Der Kern übernimmt den Wert bei jedem Start und jeder vollen Aktualisierung und merkt ihn sich im Cache. So startet die Liste auch offline richtig sortiert.
- Geschrieben wird über die Benutzer-Konfiguration von Nextcloud: `POST /ocs/v2.php/apps/provisioning_api/api/v1/config/users/spreed/conversations_sort_order` mit `configValue`. Ein ungültiger Wert gibt 400.
- Meldet der Server die Einstellung nicht, gilt die Wahl nur auf diesem Gerät und Konto.

**Aufrufe:**
- `sort_order()` gibt `activity` oder `alphabetical` zurück.
- `set_sort_order(order)` zeigt die Änderung sofort, speichert dann und nimmt sie bei einem Fehler zurück. Es gibt `null` oder einen deutschen Fehlertext zurück („Sortierung konnte nicht gespeichert werden“ oder „Keine Verbindung“).
- Beide Male kommt `RoomsChanged`. Die Plattform liest danach `sort_order()` neu, auch wenn die Änderung von einem anderen Gerät kam.

## Umstellung von den Abschnitten

Was im Kern entfallen ist und was die Plattformen dafür aufrufen:

| Bisher | Jetzt |
|---|---|
| `room_sections(query, active_token, split)` | `folder_rooms(folder, query, active_token)` |
| `toggle_section(id)`, `SectionView.collapsed`, Chevron, Zähler im Kopf | entfällt; der Zähler steht am Ordner (`folders()`). Seit 0.6.18 gibt es `room_sections` und `toggle_section` wieder, nur für die kompakte Ansicht am Desktop und mit anderen Regeln (oben). |
| `SectionView.kind`, `total`, `unread…`, `hasCall` | entfällt; `SectionView` hat nur noch `id`, `title`, `rooms` |
| Einstellung „Gruppen und Direktchats trennen“ (`split_chats`, `chatlist.split`, `splitChats`) | entfällt samt gespeichertem Wert; dafür die Ordner „Direktchats“ und „Gruppen“ |
| `categories()`, `CategoryView` | `folder_settings()`, `FolderView` |
| `categories_supported()` | `folders_supported()` |
| `create_category`, `rename_category`, `delete_category`, `move_category`, `set_category_rooms`, `set_room_categories` | dieselben mit `folder` im Namen |

Im Wortlaut der Apps gibt es „Kategorie“ nicht mehr, es heißt überall „Ordner“.

## Unterschiede zu Signal

| Signal | Bei uns | Warum |
|---|---|---|
| Ein Ordner hat Regeln: Chat-Arten, einzelne Chats, Ausnahmen, „nur Ungelesene“, „Stumme ausblenden“ | Ein eigener Ordner hat einen Namen und Chats. Die Arten gibt es als feste selbstfüllende Ordner. | Eigene Ordner liegen als Kategorien auf dem Server, und der kennt nur Name und Chats. Dafür gelten sie überall. |
| Der Zähler zählt stumme Chats mit | Chats auf „Aus“ zählen nicht; grau, wenn nichts benachrichtigen würde | Sonst bliebe die Zahl an „Alle Chats“ dauerhaft stehen. |
| „Alle stummschalten“ im Menü eines Ordners | fehlt | Ein Server-Aufruf je Chat; der Server bremst solche Serien. |
| Alle Ordner frei sortierbar, auch „Alle Chats“ | „Alle Chats“ vorn, dann die selbstfüllenden, dann die eigenen; nur die eigenen sortierbar | Die einen liegen je Gerät, die anderen auf dem Server. |
| Leiste erst nach dem ersten eigenen Ordner | Leiste von Anfang an, weil „Direktchats“ und „Gruppen“ an sind | Entspricht der bisherigen Trennung der Liste. |
| Angepinnte Chats stehen oben | Favoriten stehen oben | Talk kennt nur Favoriten. |
| Die Suche lässt die Leiste stehen | Die Leiste ist während der Suche ausgeblendet | Die Suche geht über alle Chats; ein gewählter Ordner darüber würde täuschen. |
| iOS vor 26: Kapsel mit Schatten, daneben scheinen die Zeilen durch | iOS 17 und 18: deckende Leiste | Dort ist der Kopf beim Scrollen deckend; durchscheinende Zeilen neben der Kapsel wirken wie ein Fehler. |
| Android: eigene Grautöne für den gescrollten Kopf | Die vorhandene Farbe `chip` | Keine neuen Farben. |

## Test

**Testdaten:**
- Ordner nur auf den Bot-Konten anlegen, Name „Test …“, und am Ende löschen.
- Zuordnen nur `TEST_ROOM_TOKEN`, `CALL_TEST_ROOM_TOKEN` oder das Bot-1:1.
- Danach mit `talk-cli -a a folders` prüfen, dass kein Ordner „Test …“ übrig ist, und mit `talk-cli -a a rooms --json` prüfen, dass alle `tagIds` leer sind.

**Werkzeuge:**
- Leiste prüfen: `talk-cli -a a folders [--all]`
- Liste eines Ordners: `talk-cli -a a folder rooms <id> [suche]`
- Gegenseite und Vorbereitung: `talk-cli -a a folder create|rename|delete|move|set|read …`
- Sortierung lesen und setzen: `talk-cli -a a sort [activity|alphabetical]`. Am Ende wieder `activity` setzen.
- Bot-Tests laufen unter `bot-lock.sh`.

**Was jede Plattform zeigt:**
1. Die Leiste steht fest über der Liste und läuft bei vielen Ordnern waagerecht.
2. Die Gegenseite schreibt in den Testraum, während ein anderer Ordner gewählt ist: Der Zähler erscheint an „Alle Chats“ und an jedem Ordner mit diesem Chat.
3. Testraum auf „Aus“: zählt nicht. Auf „Nur Erwähnungen“ ohne Erwähnung: grau. Mit Erwähnung: „@“.
4. App beenden und starten: „Alle Chats“ ist gewählt.
5. Ordner anlegen, Chat hinzufügen, „Aus Ordner entfernen“, umbenennen, verschieben, löschen.
6. Ein Ordner von einem anderen Gerät erscheint nach dem nächsten Abgleich.
7. Selbstfüllende Ordner entfernen und hinzufügen; ohne weitere Ordner verschwindet die Leiste.
8. Suche: Leiste weg, Treffer aus allen Chats, „Archiviert“ am Ende.
9. „Alle als gelesen markieren“ im Test-Ordner.
10. „Ungelesen“: Der offene Chat bleibt in der Liste, bis ein anderer geöffnet wird.
11. Sortierung „Name (A–Z)“, Label des Bildschirmlesers.
12. Nur Desktop, kompakte Ansicht: keine Leiste, Abschnitte in der Reihenfolge der Tabelle. Ein eingeklappter Abschnitt behält ungelesene Chats, Chats mit Anruf und den offenen Chat. Nach einem Neustart ist er weiter eingeklappt. Nachsehen mit `talk-cli -a a folder sections [id …]`.
