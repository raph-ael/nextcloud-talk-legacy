# Screenshots

Die Bilder für die Webseite und die Stores entstehen gegen den Demo-Server `core/talk-demo`, also mit erfundenen Personen und Chats. Echte Konten oder Server sind nie beteiligt.

```
scripts/screenshots/demo-server.sh start      # baut und startet talk-demo auf :8099
scripts/screenshots/desktop.sh                # Linux-Desktop (Electron, CDP); mit Szenennamen nur diese, z. B. desktop.sh kompakt konten
scripts/screenshots/mac.sh                    # macOS-Fenster mit Rahmen (vom Linux-Rechner aus, startet den Server auf dem Mac selbst)
scripts/screenshots/android.sh                # Emulator
scripts/screenshots/ios.sh                    # auf dem Mac-Host: Simulator
scripts/screenshots/demo-server.sh stop
```

- **Login:** Jeder Benutzer und jedes Passwort gehen. Mit dem Benutzer `mira` zeigt der eigene Avatar „M“.
- **Uhrzeiten:** Die Nachrichten liegen relativ zum Serverstart. Tagsüber starten, damit die heutigen Nachrichten auf „Heute“ fallen. Nachts hilft am Desktop eine andere Zeitzone für den ganzen Lauf, etwa `TZ=Pacific/Auckland scripts/screenshots/desktop.sh`: Server und App rechnen beide in Ortszeit.
- **Cache leeren:** Vor jedem Lauf den Cache der App leeren, sonst stehen alte Zeiten drin.
- **Inhalt ändern:** Texte und Personen stehen in `core/talk-demo/fixtures/`, Bilder und Ton erzeugt `fixtures/make-assets.py`.

## Szenen

Die Szenen sind auf allen Plattformen gleich:

| Name | Inhalt |
|---|---|
| `chats` | Chatliste mit der Ordner-Leiste, „Alle Chats“ gewählt. Im Bild stehen „Alle Chats“, „Direktchats“ und „Gruppen“; die eigenen Ordner „Familie & Freunde“ und „Arbeit“ liegen in der Leiste rechts außerhalb. Auf dem Desktop ist zusätzlich „Team Website“ offen. |
| `ungelesen` | „Gartenprojekt“ geöffnet an der Linie „5 ungelesene Nachrichten“, mit Bild |
| `sprachnachricht` | „Familie“ mit der Sprachnachricht |

Dazu kommen Szenen nur für den Desktop:

| Name | Inhalt |
|---|---|
| `kompakt` | Die kompakte Ansicht, „Team Website“ offen. Statt der Ordner-Leiste zeigt die Liste die Abschnitte „Favoriten“, „Familie & Freunde“, „Arbeit“, „Gruppen“ und „Direktchats“, alle offen. |
| `konten` | Zwei Konten auf zwei Servern, das Kontomenü offen, mit Zahl am zweiten Konto und am eigenen Avatar |

Jede Szene gibt es `hell` und `dunkel`.

**Servernamen im Kontomenü:** Im Menü steht unter dem Namen der Server. Damit dort weder `127.0.0.1` noch ein Port steht, bekommen die beiden Demo-Server erfundene Namen unter `.example`. Die Namen lösen nirgends auf: `demo-proxy.mjs` ist ein kleiner HTTP-Proxy, der jeden Namen an einen lokalen Port weiterreicht, und die App erreicht ihn über `http_proxy`. Am System ändert sich dabei nichts.

## Ausgabe

- Ziel ist `website/public/screenshots/<plattform>-<szene>-<hell|dunkel>.webp`, mit WebP-Qualität 85. `<plattform>` ist `desktop`, `mac`, `android` oder `ios`.
- Rohbilder kommen nicht ins Repo.
- Für AppStream bzw. Flathub braucht es zusätzlich `website/public/screenshots/desktop-chat.png`.
- **Feste Größen:**
  - Desktop: Fenster 1280×800 bei Faktor 1.
  - macOS: genau das Fenster mit Titelleiste, 1280×800, ohne Schatten, runde Ecken transparent. Die Webseite nutzt nur `chats`.
  - Android: Emulator Pixel, 1080×2400, Statusleiste im Demo-Modus mit 9:41.
  - iOS: iPhone 16 Pro, Statusleiste per `simctl status_bar override` auf 9:41.
