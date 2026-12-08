# Transkripte von Sprachnachrichten

Ein Transkriptions-Bot antwortet auf eine Sprachnachricht mit ihrem Text. In Wolkenfunk steht dieser Text in der Blase der Sprachnachricht, die Nachrichten des Bots sind nicht zu sehen. Am Server ändert sich nichts: Talk-Web und die Talk-Apps zeigen sie wie immer.

## Was als Transkript gilt
Der Absender ist ein Bot (`actorType` `bots`), und die Nachricht antwortet auf eine Sprachnachricht:

| Nachricht | Beginnt mit | oder `referenceId` beginnt mit |
|---|---|---|
| Text | `📝` | `voice-transcript` |
| Zusammenfassung | `📝 **Zusammenfassung**` | `voice-summary` |
| Text nach einer Zusammenfassung, als Antwort auf sie | `📄` | `voice-transcript` |
| Fehler | `⚠️` | `voice-transcript-failed` |

Jede andere Antwort eines Bots bleibt eine eigene Nachricht.

Die `referenceId` geht vor, sie hängt nicht am Wortlaut. Emoji und Überschrift dürfen trotzdem im Text stehen, für Talk-Web und die Talk-Apps. In der Blase fallen sie weg. Hinter dem festen Anfang steht am besten die Nummer der Sprachnachricht (`voice-transcript:1234`).

**Für Betreiber eines Bots:** Sende Transkript und Zusammenfassung mit `silent: true` und der `referenceId`. Ohne `silent` bekommt jeder dafür einen zweiten Push, und die App kann das nicht verhindern.

## Oberfläche
| Punkt | Regel |
|---|---|
| Platz | in der Blase unter dem Player, mit feiner Linie darüber, Schrift 13. Die Blase ist dann 300 breit. |
| Kurzer Text | ganz |
| Langer Text | die Zusammenfassung (Markdown), ohne sie die ersten drei Zeilen. „Ganzer Text“ klappt alles auf, „Weniger“ wieder zu. |
| Fehler | der Text des Bots, gedämpft |
| Menü | „Transkript kopieren“, wenn es einen Text gibt. „Transkribieren“ bei `transcribable`. |
| „Transkribieren“ | `transcribe(token, id)`. Solange es läuft, steht „Wird transkribiert …“ in der Blase. Ein Fehler kommt als Toast. Das Ergebnis bleibt auf diesem Gerät. |
| Chatliste | „🎤 Sprachnachricht · ‹Text›“ mit dem Namen dessen, der sie gesprochen hat |
| Ungelesen | Transkripte zählen nicht. Wer die Sprachnachricht gelesen hat, hat auch das Transkript gelesen. |
| Suche, Zitate | Ein Treffer im Transkript oder eine Antwort darauf führt zur Sprachnachricht. |
| Löschen | Moderatoren einer Gruppe löschen das Transkript mit. Sonst erlaubt Talk es nicht, auch nicht im 1:1. Dann steht es wieder als eigene Nachricht da (`returned`) und zählt nicht als ungelesen. |

## Kern-Vertrag
- `MessageView.transcript`: `{ text, summary, failure }` oder nichts. Kommt es später, meldet der Kern die Sprachnachricht mit `MessagesUpdated`.
- `MessageView.transcribable`: Es gibt keinen Text, und der Server hat eine Spracherkennung (`core:audio2text`).
- `transcribe(token, messageId)`: Fehlertext oder nichts.

## Test
Gegen `talk-demo`: `curl -d token=lena -d bot=long http://127.0.0.1:8099/demo/voice`, für `bot` auch `short`, `fail` und `none`, mit `from=me` eine eigene.

1. `short`, `long`, `fail`: je eine Blase mit Text, Zusammenfassung oder Fehler. Kein Bot im Chat, in der Liste eine ungelesene Nachricht je Sprachnachricht.
2. `none`: „Transkribieren“ im Menü, der Text erscheint in der Blase.
3. Eine eigene im 1:1 löschen: Das Transkript steht als Nachricht des Bots da.
4. `curl -d token=sommerfest -d bot=1 http://127.0.0.1:8099/demo/call`: eine Anruf-Karte, dazu „Aufnahme bereit“ (`docs/calls.md`). Ohne `bot=1` ist alles noch privat.
