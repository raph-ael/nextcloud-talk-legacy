# Medienübersicht

Was in einem Chat geteilt wurde, nach Art sortiert. Aufbau und Verhalten wie bei Signal, der Code ist eigener.

## Oberfläche

### Einstieg
- **Chat-Info:** Antippen des Namens über dem Chat oder „Chat-Info“ im Chat-Menü. In Gruppen sind das die Gruppeneinstellungen (`docs/groups.md`). In allen anderen Chats zeigt die Seite Bild, Name, Benachrichtigungen (ohne „Nur Erwähnungen“) und die Medien.
- **Abschnitt „Medien, Dateien und Links“:** die neuesten Bilder und Videos (`mediaSummary(token).recent`, am Desktop fünf) und „Alle anzeigen“.

### Übersicht
- **Titel:** Name des Chats.
- **Reiter:** Medien · Dateien · Audio · Links · Aufnahmen. „Aufnahmen“ nur bei `hasRecordings`.
- **Überschriften:** Heute, Gestern, Diese Woche (ab Montag), Dieser Monat, dann der Monat („November“), in anderen Jahren mit Jahr („Oktober 2025“). Es zählt `timestamp`, bei Aufnahmen `call.started` als Ortszeit.
- **Nachladen:** Seiten über `cursor`, bis er leer ist.
- **Leer:** „Keine Bilder oder Videos“, „Keine Dateien“, „Keine Sprachnachrichten oder Audiodateien“, „Keine Links“, „Keine Aufnahmen“. Bei einem Fehler „Konnte nicht geladen werden“ mit „Erneut versuchen“.

| Reiter | Darstellung | Antippen |
|---|---|---|
| Medien | Raster aus Quadraten, Videos mit ▶ | Bild: Vollbild, mit Wischen bzw. ←/→ durch alle geladenen Bilder. Video: in Nextcloud |
| Dateien | Name, Bildunterschrift, Größe, wer, wann. Kontakte mit Name | öffnet wie im Chat |
| Audio | Player, „Sprachnachricht“ oder Dateiname, Transkript, wer, wann | spielt ab |
| Links | Adresse ohne `https://`, der Text drumherum (`text`), wer, wann | öffnet im Browser |
| Aufnahmen | je Anruf ein Eintrag: `recorded`, erste Zeile der Zusammenfassung, `title` und „Nur du“ | Seite des Anrufs (`docs/calls.md`) |

- **Langer Druck, am Desktop Rechtsklick:**
  - „Im Chat anzeigen“, wenn `messageId > 0`
  - „Link kopieren“ bei Links
  - „Speichern“ bzw. „Teilen“ bei Dateien
  - „Für alle in den Chat stellen“ bei `call.private` und `canChat`
  - „Löschen“, wenn `ownIds` nicht leer ist und `canChat` gilt. Es löscht alle `ownIds`, Rückfrage wie im Chat.
- **Eigene Aufnahmen:** `call.private` heißt, dass nur der Nutzer die Aufnahme hat. In der Zeile steht „Nur du“, mit Text im Chat (`messageId > 0`) „Aufnahme nur bei dir“. Die Seite des Anrufs zeigt dazu „Die Aufnahme hast nur du.“ und den Knopf „Für alle in den Chat stellen“ → `shareOwnRecording(token, key)`, danach neu laden und kurz „Die Aufnahme steht jetzt im Chat“ zeigen. Hat der Nutzer etwas davon selbst geteilt (`isOwn`), steht in der Zeile „Von dir geteilt“.

## Kern (`media.rs`)
- `mediaSummary(token)` → `{ recent, hasRecordings }`
- `mediaPage(token, tab, cursor)` → `{ items, cursor, incomplete }`, das Neueste zuerst
- `mediaCallTexts(token, key)` → Zusammenfassung und Transkript. Auch für die Zeile in der Liste, wenn `summary` leer und `hasSummary` gesetzt ist, dann erst beim Sichtbarwerden.
- `mediaCallRecording(token, key)` → die Aufnahme, wenn der Eintrag ohne `attachment` kam
- `shareOwnRecording(token, key)` stellt eine behaltene Aufnahme still in den Chat, mit den Texten, die dort noch fehlen.

**Woher es kommt:**
- **Medien, Dateien, Audio:** Talks Listen `chat/{token}/share` (ab Talk 14). Audio besteht aus zwei Listen (`voice`, `audio`). Eine Seite reicht nur so weit zurück wie beide, sonst gäbe es Lücken.
- **Links:** aus dem Suchindex (`docs/search.md`), weil Talk erst ab Version 26 eine Liste hat. `incomplete`: Der Verlauf wird noch geladen oder ist länger als der Index. Dann steht am Ende der Liste „Ältere Links fehlen vielleicht noch.“
- **Aufnahmen:** Talks Liste `recording`, dazu aus dem Suchindex von Hand oder von einem Bot geteilte Dateien und Zusammenfassungen, dazu die eigenen Dateien im Talk-Ordner unter `Recording/{token}`. Zusammen gehört, was denselben Dateinamen hat. Die Liste kommt als Ganzes.
- Dateien einer Aufnahme stehen nicht noch einmal unter „Dateien“.

## Nicht dabei
Mehrfachauswahl, Sortieren nach Größe, Weiterleiten, Videos in der App abspielen. In Chats auf einem anderen Server (Föderation) liefert Talk keine Dateien.
