# Teilen – aus anderen Apps in einen Chat senden

Verbindlich für Android und iOS. Der iOS-Teil ist festgelegt, aber noch nicht in einer veröffentlichten Version. Am Desktop gibt es kein Teilen aus anderen Programmen.

Wolkenfunk steht im Teilen-Menü des Systems, und die zuletzt aktiven Chats stehen dort direkt als Ziel. Gesendet wird über denselben Weg wie aus dem Chat (`docs/attachments.md`): über den Postausgang, mit Fortschritt und Warten ohne Netz. Auf Android steht die Nachricht danach als ausstehende Blase im Chat, auf iOS sendet das Teilen-Blatt selbst und schließt erst danach.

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
| Liste | Die Chats des gewählten Kontos, Favoriten zuerst, dann nach jüngster Aktivität, ohne Ordner und ohne Titel. Das gilt auch, wenn die Chatliste nach Namen sortiert ist. Je Zeile Avatar und Name. Archivierte Chats stehen nur in den Suchtreffern, dort am Ende. |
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

## iOS

Auf iOS ist das Teilen eine eigene Erweiterung (`org.wolkenfunk.app.share`). Sie läuft im Blatt über der App, aus der geteilt wird, wählt den Chat, sendet selbst und schließt danach. Die Haupt-App öffnet sie nicht: Das erlaubt iOS einer Erweiterung nicht. Man bleibt also dort, wo man geteilt hat.

### Was Wolkenfunk annimmt
| Punkt | Regel |
|---|---|
| Arten | Bilder, Videos, Dateien, eine Web-Adresse und Text. |
| Anzahl | Je Art höchstens 20 auf einmal (Bilder, Videos, Dateien) und eine Web-Adresse. Bei mehr bietet iOS Wolkenfunk im Teilen-Menü nicht an. Die Regel steht als Liste mit Höchstzahlen in der Erweiterung, nicht als „alles“. |
| Größe | Die App setzt keine Grenze. Größe und Speicherplatz entscheidet der Server (`docs/attachments.md`). |
| Datei vor Adresse | Bietet eine geteilte Sache ein Bild, ein Video oder eine Datei an, zählt das. Eine Adresse, die daneben mitkommt, wird nicht gesendet. |
| Bild aus dem Browser | Browser geben ein Bild auf iOS nur als seine Adresse weiter, ohne die Bilddaten. Es geht deshalb als Link raus. Die Erweiterung lädt nichts aus dem Netz. |
| Adresse und Text | Kommt eine Adresse ohne Datei, zählt die Adresse; ein Titel daneben wird nicht verwendet. Text ohne Datei ist der Text der Nachricht. |
| Datei und Text | Der Text steht als Beschreibung vorbelegt. |
| Name und Typ | Wie bei „Datei“ in der App (`docs/attachments.md`): Name und MIME-Typ vom System, ohne Angabe `application/octet-stream`. |
| Nichts Brauchbares | „Das lässt sich nicht teilen“ und „Schließen“. |
| Nicht angeboten | Safari „Optionen → PDF“: iOS bietet Wolkenfunk dafür nicht an (die Regel mit Höchstzahlen zählt diese Übergabe nicht). |

### Chats im Teilen-Menü
iOS zeigt oben im Teilen-Menü Vorschläge. Die App meldet dem System dafür, in welche Chats man schreibt. Welche davon iOS zeigt und in welcher Reihenfolge, entscheidet iOS.

| Punkt | Regel |
|---|---|
| Wann | Bei jedem eigenen Senden in der App (Text, Bild, Datei, Sprachnachricht, Standort, Kontakt) und nach dem Senden aus der Erweiterung. |
| Kennung | `<Konto>|<Token>`, wie bei den Benachrichtigungen (`docs/notifications.md`). |
| Name und Bild | Der Name des Chats und sein Avatar. Ohne Bild die Initialen auf der Farbe des Chats, bei „Notizen an mich“ dessen Zeichen (`docs/chat.md`). |
| Nicht dabei | Chats, in die man nicht schreiben darf: Dorthin sendet man nicht, also wird auch nichts gemeldet. |
| Zurückziehen | Beim Abmelden alle Meldungen des Kontos, beim Verlassen eines Chats dessen Meldungen. |
| Antippen | Ein Tipp auf einen Vorschlag überspringt die Auswahl. |

Die Namen und Bilder dieser Chats gehen dabei an das System des Geräts, nicht an einen Server.

### Chat wählen
Ein Tipp auf „Wolkenfunk“ im Teilen-Menü öffnet die Auswahl.

| Punkt | Regel |
|---|---|
| Titel | „Senden an“, links „Abbrechen“. Abbrechen und Herunterwischen schließen, es wird nichts gesendet. |
| Liste | Die Chats des gewählten Kontos, Favoriten zuerst, dann nach jüngster Aktivität, ohne Ordner und ohne Titel. Je Zeile Avatar und Name. Archivierte Chats stehen nur in den Suchtreffern, dort am Ende. |
| Nicht dabei | Chats, in die man nicht schreiben darf. |
| Stand | Die Liste ist so alt wie der letzte Lauf der App. Die Erweiterung holt sie nicht vom Server. |
| Avatare | Für die 50 zuletzt aktiven Chats je Konto das Bild, für die übrigen die Initialen. |
| Suche | Suchfeld oben, filtert nach dem Namen. Ohne Treffer: „Keine Chats gefunden“. |
| Mehrere Konten | Ab zwei Konten stehen die Kontozeilen aus `docs/accounts.md` als erste Zeilen der Liste, mit Haken am gewählten Konto. Sie bleiben auch beim Suchen stehen. Vorgewählt ist das aktive Konto der App. Die Wahl ändert das aktive Konto nicht. |
| Antippen | Ein Tipp auf einen Chat geht zum Sendebildschirm. Es gibt keine Mehrfachauswahl. |
| Nicht angemeldet | Gibt es kein Konto oder ist die App seit dem Update noch nicht gelaufen: „Öffne zuerst Wolkenfunk und melde dich an“ und „Schließen“. Es wird nichts gesendet und nichts aufgehoben. |
| Anmeldung nicht lesbar | Steht das Konto im Verzeichnis, aber sein App-Passwort lässt sich nicht lesen: „Die Anmeldung ist gerade nicht lesbar. Öffne Wolkenfunk und versuche es noch einmal.“ Es wird nichts gelöscht (`docs/accounts.md`, „Lesefehler“). |
| Ziel gibt es nicht mehr | Führt ein Vorschlag zu einem Chat oder Konto, das es nicht mehr gibt: „Diesen Chat gibt es nicht mehr“, darunter die Auswahl. |

### Sendebildschirm
| Punkt | Regel |
|---|---|
| Aufbau | Links „Zurück“ zur Auswahl (nach einem Vorschlag „Abbrechen“), Titel „An: {Chat}“, rechts „Senden“. |
| Genau ein Bild | Vorschau und darunter das Feld für die Beschreibung. |
| Alles andere mit Dateien | Je Datei eine Zeile mit Symbol, Name, Größe und ✕. Darunter das Feld für die Beschreibung; sie hängt an der letzten Datei. Ist die letzte Zeile entfernt, schließt das Blatt, nichts ist gesendet. |
| Nur Text oder Adresse | Ein Textfeld mit dem Geteilten, es lässt sich ändern. Gesendet wird direkt als Nachricht. Im Chat entsteht kein Entwurf, und ein vorhandener Entwurf bleibt unberührt. Mit leerem Feld ist „Senden“ aus. |
| Bilder | Gehen raus wie aus der Mediathek der App: verkleinert und ohne Metadaten. Die längste Kante hat hier höchstens 2016 statt 2048 Pixel: So muss ein Foto mit 12 oder 48 Megapixeln nie in voller Größe im Speicher liegen. Als Bild zählt dasselbe wie auf Android (oben, „Nach der Wahl“): GIF, SVG und was das Gerät nicht dekodieren kann, geht unverändert als Datei. |
| Videos und Dateien | Unverändert. |
| Reihenfolge | Wie geteilt. Die Sachen kommen in dieser Reihenfolge im Chat an. |
| Kein Zitat | Geteiltes hängt nie an einer Antwort. |
| Nicht lesbar | „Datei konnte nicht gelesen werden“, die übrigen bleiben in der Liste, nichts ist gesendet. |

### Senden
Die Erweiterung sendet über den Postausgang des Kerns, ohne den Abgleich zu starten (`startSending()`, siehe unten). Sie hat dafür einen eigenen, leeren Datenordner.

| Punkt | Regel |
|---|---|
| Fortschritt | Nach „Senden“ zeigt das Blatt den Fortschritt, bei mehreren Sachen dazu „2 von 5“. Die Eingaben sind gesperrt, Herunterwischen schließt das Blatt jetzt nicht. |
| Fertig | Ist alles gesendet, schließt das Blatt von selbst. |
| Abbrechen | Bleibt möglich. Was schon gesendet ist, bleibt gesendet, der Rest wird verworfen, auch was noch vorbereitet wird. Eine Datei, deren Upload gerade lief, kann im Ordner auf dem Server liegen bleiben; im Chat erscheint sie nicht. |
| Ohne Netz | „Wartet auf Netz …“. Es geht von selbst raus, solange das Blatt offen ist. „Erneut versuchen“ stößt es sofort an. |
| Fehler | Die Meldung des Postausgangs mit „Erneut versuchen“ und „Abbrechen“. Vor einem neuen Versuch prüft der Postausgang, ob die Nachricht schon ankam: Nichts kommt doppelt. |
| Keine Warteschlange | Was beim Schließen des Blatts nicht gesendet war, ist verworfen und wird nie später nachgesendet. Die Erweiterung leert ihren Datenordner bei jedem Start. |
| Wegwechseln | Verlässt man beim Senden die App, aus der geteilt wird, hält iOS die Erweiterung nach kurzer Zeit an. Beim Zurückkommen geht es weiter; ist die Verbindung dabei abgerissen, greifen „Ohne Netz“ und „Fehler“. |
| Benachrichtigung | Die Erweiterung zeigt keine. „Nicht gesendet“ gibt es hier nur im Blatt. |
| In der App | Die Nachricht erscheint im Chat, sobald die App das nächste Mal abgleicht, wie eine von einem anderen Gerät gesendete. |

### Was die Erweiterung liest
| Punkt | Regel |
|---|---|
| Verzeichnis | Die App legt im gemeinsamen Ordner von App und Erweiterung (App-Gruppe) ein kleines Verzeichnis ab: die Konten (Kennung, Name, Server-Zeile, welches aktiv ist) und je Konto die Chats (Token, Name, Art, letzte Aktivität, Favorit, archiviert, schreibbar, Avatar-Version), dazu die Avatare als Bilddateien. Nachrichten stehen dort nicht. |
| Schreiben | Wenn sich die Chatliste ändert, gebremst, nur bei Änderung und als Ganzes ersetzt, nie halb geschrieben. |
| Abmelden | Der Teil des Kontos wird gelöscht, mit seinen Avataren. |
| Datenbank | Die Datenbank des Kerns bleibt im Ordner der App. Im gemeinsamen Ordner liegt keine Datenbank. |
| Zugangsdaten | Die Erweiterung liest das App-Passwort des gewählten Kontos aus dem Schlüsselbund der App; die Einträge bleiben, wo sie sind (`docs/accounts.md`). Sie schreibt und löscht dort nichts. |
| Speicher | iOS gibt einer Erweiterung rund 120 MB. Dateien werden deshalb als Datei übernommen, nie ganz in den Speicher geladen, und Bilder beim Verkleinern nie in voller Größe dekodiert. |

### Kern
`startSending()` startet nur den Postausgang: `enqueueText` und `enqueueFile`, Fortschritt als `OutboxChanged`, `waitOutboxIdle()`, `retrySend`, `discard`. Es gibt keinen Abgleich, keine Chatliste, keine Live-Verbindung und keine Anrufe. Die direkten Funktionen `send` und `sendFile` benutzt die Erweiterung nicht.

### Test
Am Testgerät mit dem Bot-Konto, nur in den Testräumen, mit selbst erzeugten Testdateien.

1. Aus „Fotos“: ein Bild (Vorschau, Beschreibung, kommt verkleinert an), mehrere Bilder, ein Video.
2. Aus „Dateien“: eine PDF und eine Datei von 50 MB. Beide kommen unverändert an, der Fortschritt läuft.
3. Aus dem Browser: ein Link (Textfeld, kommt als Nachricht an) und ein Bild (kommt als Link an).
4. Text aus einer Auswahl: Textfeld, ändern, senden. Der Entwurf im Chat ist danach unverändert.
5. Datei mit Text: Der Text steht als Beschreibung.
6. Drei Sachen gemischt, eine davon entfernen: Reihenfolge stimmt, Beschreibung an der letzten.
7. Suche in der Auswahl: filtert, findet archivierte Chats, ohne Treffer der Hinweis.
8. Zwei Konten: Kontowahl, Senden ins nicht aktive Konto, das aktive Konto der App bleibt.
9. Vorschlag im Teilen-Menü antippen: keine Auswahl. Nach dem Verlassen des Chats und nach dem Abmelden ist der Vorschlag weg.
10. Ohne Netz senden: „Wartet auf Netz …“, geht nach dem Einschalten genau einmal raus. Abbrechen vorher: nichts kommt an, auch später nicht.
11. Beim Senden einer großen Datei die App wechseln und zurückkommen: Es geht weiter oder zeigt den Fehler, nichts kommt doppelt.
12. Abbrechen in Auswahl und Sendebildschirm: nichts gesendet.
13. Abgemeldet: der Hinweis. Nach dem Abmelden sind Verzeichnis und Vorschläge weg.
14. Update über eine Version ohne Erweiterung: Anmeldung, Push und Anrufe unverändert.
15. Speicher der Erweiterung bei 20 Bildern und bei der Datei von 50 MB bleibt klar unter der Grenze.
