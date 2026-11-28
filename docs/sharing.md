# Teilen – aus anderen Apps in einen Chat senden

Verbindlich für Android. Der iOS-Teil am Ende ist geplant und noch nicht gebaut. Am Desktop gibt es kein Teilen aus anderen Programmen.

Wolkenfunk steht im Teilen-Menü des Systems, und die zuletzt aktiven Chats stehen dort direkt als Ziel. Gesendet wird über denselben Weg wie aus dem Chat (`docs/attachments.md`): Postausgang, Fortschritt an der Blase, Warten ohne Netz.

Geteilt wird immer in genau einen Chat. Mehrere Chats auf einmal gibt es nicht.

## Android

### Was Wolkenfunk annimmt
| Punkt | Regel |
|---|---|
| Arten | Text und Links (`text/plain`), Bilder, Videos, Audio und jede andere Datei, auch mehrere auf einmal (`SEND` und `SEND_MULTIPLE`). |
| Text | Es zählt `EXTRA_TEXT`. Der Betreff (`EXTRA_SUBJECT`) wird nicht verwendet. |
| Dateien | Nur `content://`-Adressen. Alles andere (`file://` und der Rest) wird nicht gelesen, ebenso keine Adresse, die auf Wolkenfunks eigenen Dateianbieter zeigt: Sonst könnte eine fremde App Wolkenfunks eigene Dateien zum Senden unterschieben. |
| Nichts Brauchbares | Enthält das Geteilte weder Text noch eine lesbare Adresse, zeigt die App „Das lässt sich nicht teilen“ und schließt. |
| Anzahl und Größe | Die App setzt keine Grenze. Größe und Speicherplatz entscheidet der Server (`docs/attachments.md`). |

### Chats im Teilen-Menü
Die App meldet dem System ihre zuletzt aktiven Chats als Ziele (Sharing Shortcuts). Welche davon das Teilen-Menü zeigt und in welcher Reihenfolge, entscheidet Android.

| Punkt | Regel |
|---|---|
| Auswahl | Die höchstens 10 Chats mit der jüngsten Aktivität, über alle Konten zusammen. Favoriten stehen hier nicht vorn. |
| Nicht dabei | Archivierte Chats, Chats, in die man nicht schreiben darf (`readOnly`, `canChat` falsch), das Änderungsprotokoll und ehemalige Einzelchats. |
| Kennung | `<Konto>|<Token>`, wie bei den Benachrichtigungen (`docs/notifications.md`). |
| Name | Der Name des Chats. |
| Bild | Der Avatar des Chats, rund. Ohne Bild die Initialen auf der Farbe des Chats, bei „Notizen an mich“ dessen Zeichen (`docs/chat.md`). |
| Aktualisieren | Wenn sich die Chatliste ändert, gebremst und nur, wenn sich Auswahl, Reihenfolge, ein Name oder ein Avatar geändert hat. Nach eigenem Senden in einem Chat rückt dieser nach vorn. |
| Abmelden | Die Chats des Kontos verschwinden aus dem Teilen-Menü und von den Abkürzungen. Verlässt man einen Chat, verschwindet er ebenso. |
| App-Symbol | Dieselben Chats erscheinen als Abkürzungen, wenn man lange auf das App-Symbol drückt. Ein Tipp öffnet den Chat in seinem Konto, wie ein Tipp auf eine Benachrichtigung. |
| Android 8 und 9 | Dort liefert die Brücke `androidx.sharetarget` die Ziele. |

Die Namen und Bilder dieser Chats gehen dabei an das System des Geräts (Teilen-Menü, Startbildschirm), nicht an einen Server.

### Chat wählen
Ein Tipp auf „Wolkenfunk“ im Teilen-Menü öffnet die Auswahl. Ein Tipp auf einen Chat im Teilen-Menü überspringt sie.

| Punkt | Regel |
|---|---|
| Titel | „Senden an“, links ✕ „Abbrechen“. Abbrechen und Zurück schließen, es wird nichts gesendet. |
| Liste | Die Chats des gewählten Kontos, Favoriten zuerst, dann nach jüngster Aktivität, ohne Abschnitte. Das gilt auch, wenn die Chatliste nach Namen sortiert ist. Je Zeile Avatar und Name. Archivierte Chats stehen nur in den Suchtreffern, dort am Ende. |
| Nicht dabei | Chats, in die man nicht schreiben darf. |
| Suche | Suchfeld oben, filtert nach dem Namen wie die Chatliste (`docs/search.md`). Nachrichten-Treffer gibt es hier nicht. Ohne Treffer: „Keine Chats gefunden“. |
| Mehrere Konten | Ab zwei Konten stehen die Kontozeilen aus `docs/accounts.md` als erste Zeilen der Liste, mit Haken am gewählten Konto. Sie bleiben auch beim Suchen stehen. Vorgewählt ist das aktive Konto. Die Wahl ändert das aktive Konto nicht. |
| Antippen | Ein Tipp auf einen Chat geht zum nächsten Schritt. Es gibt keine Mehrfachauswahl. |
| Nicht angemeldet | Statt der Liste „Melde dich zuerst in Wolkenfunk an“ und der Knopf „Wolkenfunk öffnen“. Es wird nichts gesendet und nichts aufgehoben. |
| Ziel gibt es nicht mehr | Führt ein Ziel aus dem Teilen-Menü zu einem Chat oder Konto, das es nicht mehr gibt, zeigt die App „Diesen Chat gibt es nicht mehr“ und öffnet die Auswahl. |

### Nach der Wahl
| Geteilt wird | Was passiert |
|---|---|
| Nur Text | Der Chat öffnet sich in der App, der Text steht im Eingabefeld. Steht dort schon etwas (Entwurf), bleibt es, und der Text kommt in einer neuen Zeile dahinter. Gesendet wird erst mit dem Senden-Knopf. Das gilt auch, wenn der Chat schon offen war. |
| Genau ein Bild | Der Sendebildschirm für Bilder: Vorschau, „An: {Chat}“, Beschreibung. Das Bild geht wie aus der Galerie raus, verkleinert und ohne Metadaten. |
| Alles andere (Video, Audio, Datei, mehrere) | Der Sendebildschirm für Dateien aus `docs/attachments.md`: je Datei eine Zeile mit ✕, Beschreibung an der letzten. Unter dem Titel steht hier zusätzlich „An: {Chat}“. Bilder darin gehen wie aus der Galerie raus, alles andere unverändert. |
| Datei und Text zusammen | Der Text steht als Beschreibung vorbelegt und lässt sich ändern. |

Als Bild zählt hier `image/*` außer `image/gif` und `image/svg+xml`, wenn das Gerät es dekodieren kann. Alles andere mit `image/*` (GIF, SVG, und was sich nicht dekodieren lässt, etwa TIFF oder Rohformate) geht unverändert als Datei, also in voller Größe und mit seinen Metadaten, wie über „Datei“.

- **Kein Zitat:** Geteiltes hängt nie an einer Antwort.
- **Nicht lesbar:** „Datei konnte nicht gelesen werden“, die übrigen bleiben in der Liste, nichts ist gesendet (`docs/attachments.md`).
- **Nach dem Senden** schließt das Teilen, und die App öffnet den Chat in seinem Konto. Die Nachricht steht dort als ausstehende Blase mit Fortschritt. Ohne Netz wartet sie („Wartet auf Netz …“).
- **Anderes Konto:** Gesendet wird im gewählten Konto, auch wenn ein anderes aktiv ist. Danach wechselt die App dorthin. Ist der Wechsel wegen eines laufenden Anrufs gesperrt (`docs/accounts.md`), bleibt die App, wo sie ist, und das Teilen schließt mit „Gesendet an {Chat}“. Geteilter Text ist dann nicht gesendet: Er steht als Entwurf in dem Chat, und die Meldung lautet „Als Entwurf in {Chat} abgelegt“.
- **Fehlgeschlagen:** Es gelten die Regeln des Postausgangs, samt Benachrichtigung „Nicht gesendet“.

### Test
Am Testgerät mit dem Bot-Konto, nur in den Testräumen. Die Befehle unten stehen für das Muster; Adressen von Bildern liefert `adb shell content query --uri content://media/external/images/media --projection _id`.

1. `adb shell dumpsys shortcut`: Die Ziele sind da, mit Kategorie, Rang und Kennung `<Konto>|<Token>`, höchstens 10, ohne archivierte und schreibgeschützte Chats.
2. Echtes Teilen-Menü aus Galerie und Dateien-App: „Wolkenfunk“ und Chats mit Avatar und Name erscheinen.
3. Text teilen (`am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT …`), Chat wählen: Der Chat öffnet sich, der Text steht im Eingabefeld, nichts ist gesendet. Noch einmal mit vorhandenem Entwurf: Beides steht da. Noch einmal, während der Chat offen ist.
4. Ein Bild: Vorschau mit „An: …“, Beschreibung, senden. Der Chat öffnet sich, die Gegenseite sieht ein verkleinertes Bild mit Beschreibung.
5. Ein Video und eine PDF: Dateiliste, kommen unverändert an.
6. Drei Sachen gemischt (zwei Bilder, eine PDF), eine davon entfernen: Reihenfolge stimmt, Beschreibung an der letzten, die Bilder sind verkleinert.
7. Datei mit Text: Der Text steht als Beschreibung.
8. Ziel aus dem Teilen-Menü (oder `EXTRA_SHORTCUT_ID`): keine Auswahl, gleich der Sendebildschirm. Mit einer Kennung, die es nicht gibt: Hinweis, dann die Auswahl.
9. Ohne Netz senden: „Wartet auf Netz …“, geht danach von selbst raus.
10. `file://`-Adresse und eine nicht lesbare Adresse: Hinweis, nichts gesendet.
11. Suche in der Auswahl: filtert, findet archivierte Chats, ohne Treffer der Hinweis.
12. Abgemeldet: Hinweis mit „Wolkenfunk öffnen“. Nach dem Abmelden sind die Ziele weg (`dumpsys shortcut`).
13. Zwei Konten (Emulator): Kontowahl, Senden ins nicht aktive Konto, danach ist dieses aktiv. Während eines Anrufs im anderen Konto: kein Wechsel, „Gesendet an …“.
14. Lange auf das App-Symbol drücken, Abkürzung antippen: Der Chat öffnet sich.
15. Abbrechen in der Auswahl und im Sendebildschirm: nichts gesendet, kein Entwurf verändert.

## iOS (geplant)

Noch nicht gebaut. Festgelegt ist:

- Eine Teilen-Erweiterung mit eigener Chat-Auswahl (Suche, ab zwei Konten Kontowahl) und Sendebildschirm mit Beschreibung. Sie sendet selbst und zeigt den Fortschritt. Danach schließt sie, man bleibt in der App, aus der geteilt wurde.
- Sie sendet nur mit Netz. Ohne Netz zeigt sie einen Fehler mit „Erneut versuchen“; eine Warteschlange gibt es dort nicht.
- Text steht in einem Feld der Erweiterung und wird direkt gesendet, er landet nicht als Entwurf im Chat.
- Chats, in die man zuletzt geschrieben hat, erscheinen als Vorschläge im Teilen-Menü. Die App meldet sie dem System bei jedem eigenen Senden und zieht sie beim Abmelden und beim Verlassen eines Chats zurück.
- Die Erweiterung liest die Chatliste aus einem kleinen Verzeichnis, das die App in einem gemeinsamen Ordner ablegt, und die Zugangsdaten aus der gemeinsamen Schlüsselbund-Gruppe (`docs/accounts.md`). Die Datenbank des Kerns bleibt im Ordner der App.
