# „Nicht stören“

Ruhe auf Knopfdruck oder nach Feierabend, auf allen Geräten des Kontos. Dieser Vertrag gilt für alle Plattformen.

Es gibt keine eigene Stummfunktion: „Nicht stören“ ist der Nextcloud-Status `dnd`. Dann schickt der Server keinen Push, und der Kern meldet und klingelt nicht (`docs/notifications.md`). Das gilt auch für die offizielle Talk-App. Was in der Zeit kam, wird später nicht nachgemeldet; es steht ungelesen in der Chatliste.

Alles gilt pro Konto, also für das aktive.

## Seite „Nicht stören“

Einstellungen, Startseite: die erste Zeile **„Nicht stören“** mit Mond, rechts gedämpft der Stand. Sie fehlt, wenn `dnd().supported` falsch ist (Server ohne Benutzerstatus).

| Zustand | Text |
|---|---|
| aus | „Aus“ |
| Ende heute | „Bis 18:00“ |
| Ende morgen | „Bis morgen, 8:00“ |
| Ende später | „Bis 12.12., 8:00“ |
| `bySchedule` | „Bis zur Arbeitszeit“ |
| an ohne Ende | „An“ |

**Erster Abschnitt:**
- „Nicht stören ist aus“ bzw. „Nicht stören ist an“, darunter der Stand, wenn er mehr sagt als „An“. Ist es an, steht daneben „Ausschalten“.
- Überschrift „Einschalten“, wenn es an ist „Dauer ändern“. Darunter vier Zeilen, ein Klick gilt sofort:
  - „1 Stunde“, „4 Stunden“
  - „Bis morgen, 8:00“; zwischen 0 und 8 Uhr „Bis 8:00“ (heute)
  - „Bis ich es ausschalte“
- Hinweis: „Keine Benachrichtigungen und keine Anrufe, auf allen Geräten. Andere sehen den Status „Nicht stören“.“ Mit `importantSupported` dazu „Ausnahmen: Rechtsklick auf den Chat in der Liste, „Benachrichtigungen“.“, am Handy „Ausnahmen: Chat in der Liste lange gedrückt halten, „Benachrichtigungen“.“

**Zweiter Abschnitt, Schalter „Nur in der Arbeitszeit benachrichtigen“:**
- Untertitel: „Außerhalb davon schaltet der Server „Nicht stören“ ein, mit ein paar Minuten Verzug“.
- Der Stand kommt mit `dndSchedule()` beim Öffnen der Seite vom Server. Ohne Verbindung steht dort „Arbeitszeit laden“ zum Wiederholen.
- Ist er an, stehen darunter die Wochentage „Mo“ bis „So“ zum An- und Abwählen (mindestens einer bleibt) und „Von“ und „Bis“. Vorgabe ist Mo–Fr, 8:00 bis 17:00. Jede Änderung gilt sofort.
- Liegt „Von“ nicht vor „Bis“, steht dort „„Von“ muss vor „Bis“ liegen.“, und gespeichert wird nichts.
- Hinweis: „Diese Zeiten nutzt auch der Nextcloud-Kalender, wenn andere Termine mit dir planen.“
- `custom`: Die Zeiten in Nextcloud sind genauer, als die App zeigen kann (Pausen, je Tag verschieden). Statt Tagen und Uhrzeit steht der Link „Arbeitszeit in Nextcloud einstellen“ (`url`). Der Kern überschreibt solche Zeiten nie, der Schalter geht trotzdem.
- `on == null`: Der Server verrät den Stand nicht. Dann steht nur der Link da.

**Fehler** kommen als Toast.

## Mond am eigenen Avatar

Solange „Nicht stören“ an ist, trägt der eigene Avatar oben in der Chatliste unten rechts einen kleinen Mond. Sein Label endet dann mit „, Nicht stören ist an“.

## Ausnahmen

Im Chat-Menü unter „Benachrichtigungen“, unter den Stufen und einem Trenner: das Häkchen **„Auch bei „Nicht stören““** (`isImportant`, `setImportant`). Nachrichten und Anrufe aus diesem Chat kommen dann auch bei „Nicht stören“. Die Stufe gilt weiter: Bei „Nur Erwähnungen“ melden nur Erwähnungen. In Talk heißt das „wichtige Unterhaltung“. Ohne `importantSupported` fehlt der Eintrag.

## Kern-Vertrag

| Aufruf | Wirkung |
|---|---|
| `dnd()` | `{ supported, importantSupported, on, until, bySchedule }`, ohne Netz |
| `setDnd(until)` | an bis `until` (Unix-Sekunden) oder ohne Ende (`null`) |
| `clearDnd()` | aus, egal wodurch es an ist |
| `dndSchedule()` | `{ on, hours: { days, from, to }, custom, url }`; in `talk-ffi` `days`, `from` und `to` direkt. `days` sind `MO` bis `SU`, die Zeiten Minuten seit Mitternacht |
| `setDndSchedule(on, days, from, to, timezone)` | `timezone` ist die des Geräts („Europe/Berlin“). Sie gilt nur, wenn der Server die Zeitzone des Benutzers nicht kennt |
| `setImportant(token, on)` | wirkt sofort, bei einem Fehler zurück |

Änderungen geben `null` oder einen deutschen Text zurück. Das Ereignis `dndChanged` kommt bei jeder sichtbaren Änderung, auch von anderen Geräten; dafür liest der Kern den Status mit jedem vollständigen Abruf der Chatliste, also nach spätestens einer Minute. Das Ende (`until`) meldet er selbst, auch ohne Netz, nach höchstens 10 Sekunden.

## Am Server

**Von Hand** (`user_status`):
- **Mit Ende:** erst die Statusnachricht mit `clearAt`, dann der Status `dnd`. Bricht es dazwischen ab, bleibt so nie ein endloses „Nicht stören“ stehen. Bei `clearAt` löscht der Server Status und Nachricht. Eine eigene Statusnachricht („Homeoffice“) bleibt bis dahin stehen und ist danach weg.
- **Ohne Ende:** der Status; eine Nachricht mit `clearAt` oder eine des Servers (Anruf, Verfügbarkeit, Abwesenheit, Kalender) wird gelöscht.
- **Aus:** Eine Nachricht des Servers nimmt `revert/{messageId}` zurück, damit der Status davor wiederkommt. Steht danach noch `dnd`, wird er `online`.

**Arbeitszeit:**
- Es ist die „Verfügbarkeit“ aus den persönlichen Einstellungen von Nextcloud, die Eigenschaft `calendar-availability` am Kalender-Eingang (`PROPFIND`, `PROPPATCH`).
- Das Umschalten macht ein Hintergrund-Job des Servers, wenn `user_status_automation` auf `yes` steht. Am Cron alle 5 Minuten hängt der Verzug. Jedes Speichern mit `yes` stößt den Job neu an.
- Wer abends von Hand ausschaltet, bekommt bis zum nächsten Feierabend alles.
- **Ob der Schalter an ist, verrät keine API,** nur der Startwert `initial-state-dav-user_status_automation` in der Seite `/settings/user/availability`. Deshalb liest der Kern diese Seite, und nur beim Öffnen von „Nicht stören“.
- Ausschalten lässt die Zeiten stehen und beendet ein laufendes „Nicht stören“ aus der Arbeitszeit sofort.

## Nicht dabei

„Online“, „Abwesend“ und „Unsichtbar“: „Online“ verfällt am Server nach 15 Minuten, wenn kein Client es erneuert, und Wolkenfunk tut das nicht.

## Prüfen

- Demo-Server: `curl -d status=dnd -d messageId=availability http://127.0.0.1:8098/demo/status` wie der Server am Feierabend, `status=online` wieder aus.
- `talk-cli --account b dnd [on --minutes 1 | off | hours | hours-off]`, ohne Angabe nur der Stand.
