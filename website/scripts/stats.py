#!/usr/bin/env python3
"""Besucherzahlen von wolkenfunk.org und pkg.wolkenfunk.org aus den Protokollen des Webservers.

    website/scripts/stats.py            Protokolle holen, Tageszahlen speichern, Bericht schreiben
    website/scripts/stats.py --report   nur den Bericht aus den gespeicherten Tageszahlen

Kein Skript auf der Seite, kein Cookie: Gezählt wird, was der Webserver ohnehin protokolliert
(siehe Datenschutzerklärung). Gespeichert werden nur Tagessummen, nie IP-Adressen oder
Browserkennungen. Die Protokolle selbst bleiben auf dem Server und verfallen dort nach 15 Tagen;
deshalb sollte das Skript mindestens alle paar Tage laufen.

Was zählt:
- Besucher: verschiedene Paare aus Adresse und Browserkennung pro Tag, die eine Seite UND das
  Stylesheet oder platform.js geladen haben. Echte Browser laden beides, die meisten Bots nur
  die Seite. Ausgenommen: bekannte Bots und Werkzeuge, private Adressen und die Adresse, von der
  dieses Skript den Server erreicht (also wir selbst).
- Herkunft: externe verweisende Seiten dieser Besucher, je Besucher einmal pro Tag.
- Downloads: Installationsdateien, je Adresse, Browser und Datei einmal pro Tag.
- Aktive Installationen (Schätzung): verschiedene Adressen, die nach Updates fragen: der
  Updater der Desktop-App (Windows, Mac, AppImage), APT und Flatpak. Mehrere Rechner hinter
  einer Adresse zählen einmal, ein Rechner mit wechselnder Adresse mehrfach.
- Link-Vorschauen: Abrufe von Mastodon, Discourse & Co., wenn jemand einen Link teilt.
- Stores (wenn eingerichtet): neue Installationen und Updates aus den Tagesberichten von App
  Store Connect und Google Play. Beide kommen mit Verzug (App Store etwa einen Tag, Google Play
  zwei bis drei); jeder Lauf holt fehlende Tage der letzten zwei Wochen nach.

Einstellungen (Umgebung oder .env im Repo, wie scripts/pkg-env.sh):
  PKG_HOST     SSH-Ziel des Servers
  WEBLOG_CMD   Befehl dort, der alle Zugriffsprotokolle ausgibt (auch die gepackten)
  STATS_DIR    Ablage, Standard ~/.local/share/wolkenfunk-stats (days/*.json, stores/*.json,
               index.html)
  ASC_STATS_ENV     Datei mit ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_FILE (relativ zur Datei),
                    ASC_VENDOR_NUMBER, ASC_APP_ID; ein API-Schlüssel mit der Rolle „Verkauf und
                    Berichte“ genügt. Ohne: keine App-Store-Zahlen.
  PLAY_STATS_KEY    JSON-Schlüssel eines Dienstkontos mit dem Play-Recht „App-Informationen ansehen
                    und Bulk-Berichte herunterladen“. Ohne: keine Google-Play-Zahlen.
  PLAY_DEVELOPER_ID Nummer des Entwicklerkontos (aus der Adresse der Play Console)
  PLAY_PACKAGE      Paketname, Standard org.wolkenfunk.app
Für die Stores braucht Python PyJWT mit cryptography.
"""
import collections
import csv
import datetime as dt
import gzip
import io
import html
import ipaddress
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import quote, urlencode, urlsplit
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[2]
TZ = ZoneInfo("Europe/Berlin")
PKG_DIRS = {"apt", "appimage", "windows", "mac", "android", "flatpak"}
PAGES = {"/": "Start", "/download/": "Download", "/funktionen/": "Funktionen",
         "/datenschutz/": "Datenschutz", "/impressum/": "Impressum"}
MARKERS = {"/styles.css", "/platform.js"}
OWN_HOSTS = ("wolkenfunk.org",)

BOT = re.compile(
    r"bot\b|bot/|crawl|spider|slurp|curl|wget|python|go-http|java/|okhttp|libwww|httpclient|axios"
    r"|node-fetch|undici|headless|electron/|lighthouse|monitor|uptime|feed|scan|check|preview"
    r"|facebookexternalhit|embedly|whatsapp|telegram|discourse|mastodon|akkoma|pleroma|misskey"
    r"|friendica|gotosocial|iframely|bitlybot|google-read|zgrab|masscan|nuclei|audit|research|outreach|censys|inspect"
    r"|playstore|^google|midp|symbian|netfront"
    r"|^-$|^$", re.I)
PREVIEW = [("Mastodon / Fediverse", re.compile(r"mastodon|akkoma|pleroma|misskey|friendica|gotosocial|fediverse", re.I)),
           ("Discourse (Foren)", re.compile(r"discourse", re.I)),
           ("Messenger", re.compile(r"whatsapp|telegram|signal|matrix|element|slack|discord", re.I)),
           ("Soziale Netze", re.compile(r"facebookexternalhit|twitterbot|linkedinbot|redditbot|bluesky|cardyb", re.I))]
LINE = re.compile(r'(\S+) \S+ \S+ \[([^\]]+)\] "(\S+) (\S+)[^"]*" (\d{3}) \S+ "([^"]*)" "([^"]*)"')
INSTALLER = re.compile(r"\.(exe|dmg|zip|AppImage|apk|deb|flatpakref)$")
UPDATER = {"windows": re.compile(r"^/windows/latest\.yml$"),
           "mac": re.compile(r"^/mac/latest-mac\.yml$"),
           "appimage": re.compile(r"^/appimage/latest-linux\.yml$"),
           "apt": re.compile(r"^/apt/dists/[^/]+/InRelease$"),
           "flatpak": re.compile(r"^/flatpak/repo/summary(\.idx)?$")}
UPDATER_UA = {"windows": "electron-builder", "mac": "electron-builder", "appimage": "electron-builder",
              "apt": "APT-HTTP", "flatpak": ("Flatpak", "libostree")}
STORE_DAYS = 14
# Produktart im Verkaufsbericht von Apple, ohne die Buchstaben für Plattform (F, T): 1 neu, 3 erneut, 7 Update
ASC_KINDS = {"1": "installs", "3": "redownloads", "7": "updates"}
STORE_LABELS = {("appstore", "installs"): "App Store: neu",
                ("appstore", "redownloads"): "App Store: erneut",
                ("appstore", "updates"): "App Store: Updates",
                ("play", "installs"): "Google Play: neu",
                ("play", "updates"): "Google Play: Updates"}
CHANNELS = {"windows": "Windows", "mac": "macOS", "appimage": "AppImage", "apt": "APT-Paketquelle",
            "flatpak": "Flatpak", "android": "Android (APK)", "deb": ".deb-Datei"}


def env(key, default=None):
    if os.environ.get(key):
        return os.environ[key]
    try:
        for line in (ROOT / ".env").read_text().splitlines():
            if line.startswith(key + "="):
                default = line.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    return default


def fetch():
    """Alle Protokollzeilen und die eigene Adresse, wie der Server sie sieht."""
    host, cmd = env("PKG_HOST"), env("WEBLOG_CMD")
    if not host or not cmd:
        sys.exit("PKG_HOST und WEBLOG_CMD fehlen (Umgebung oder .env)")
    script = f'echo "${{SSH_CLIENT%% *}}"; {cmd}'
    out = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20", host, script],
                         check=True, capture_output=True, text=True, errors="replace").stdout
    own, _, rest = out.partition("\n")
    return own.strip(), rest.splitlines()


def http(url, headers=None, data=None):
    req = urllib.request.Request(url, data=data, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def store_file(folder, date):
    f = folder / f"{date}.json"
    return f, (json.loads(f.read_text()) if f.exists() else {"date": date})


def appstore(folder):
    """Tageszahlen aus den Verkaufsberichten von App Store Connect (je Tag ein Bericht)."""
    conf = env("ASC_STATS_ENV")
    if not conf:
        return
    import jwt
    c = dict(line.split("=", 1) for line in Path(conf).read_text().splitlines()
             if "=" in line and not line.startswith("#"))
    key = (Path(conf).parent / c["ASC_KEY_FILE"]).read_text()
    now = int(time.time())
    token = jwt.encode({"iss": c["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                       key, algorithm="ES256", headers={"kid": c["ASC_KEY_ID"], "typ": "JWT"})
    today = dt.datetime.now(TZ).date()
    for back in range(1, STORE_DAYS + 1):
        date = (today - dt.timedelta(days=back)).isoformat()
        f, rec = store_file(folder, date)
        if "appstore" in rec:
            continue
        q = urlencode({"filter[frequency]": "DAILY", "filter[reportType]": "SALES",
                       "filter[reportSubType]": "SUMMARY", "filter[version]": "1_1",
                       "filter[vendorNumber]": c["ASC_VENDOR_NUMBER"], "filter[reportDate]": date})
        status, body = http("https://api.appstoreconnect.apple.com/v1/salesReports?" + q,
                            {"Authorization": "Bearer " + token, "Accept": "application/a-gzip"})
        counts = dict.fromkeys(ASC_KINDS.values(), 0)
        if status == 200:
            rows = list(csv.DictReader(io.StringIO(gzip.decompress(body).decode()), delimiter="\t"))
            for row in rows:
                kind = ASC_KINDS.get(row["Product Type Identifier"].strip("FT"))
                if row["Apple Identifier"] == c["ASC_APP_ID"] and kind:
                    counts[kind] += max(0, int(float(row["Units"])))
        elif status == 404 and back < 4:
            continue  # Bericht noch nicht fertig
        elif status != 404:  # 404 bei älteren Tagen: kein Download im ganzen Konto
            print(f"App Store: HTTP {status} für {date}", file=sys.stderr)
            return
        rec["appstore"] = counts
        folder.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps(rec, indent=1, sort_keys=True))


def play(folder):
    """Tageszahlen aus den Installationsberichten von Google Play (eine CSV-Datei je Monat)."""
    keyfile, dev = env("PLAY_STATS_KEY"), env("PLAY_DEVELOPER_ID")
    if not keyfile or not dev:
        return
    import jwt
    sa = json.loads(Path(keyfile).read_text())
    now = int(time.time())
    assertion = jwt.encode({"iss": sa["client_email"], "scope": "https://www.googleapis.com/auth/devstorage.read_only",
                            "aud": sa["token_uri"], "iat": now, "exp": now + 900}, sa["private_key"], algorithm="RS256")
    status, body = http(sa["token_uri"], data=urlencode(
        {"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion}).encode())
    if status != 200:
        print(f"Google Play: Anmeldung fehlgeschlagen (HTTP {status})", file=sys.stderr)
        return
    auth = {"Authorization": "Bearer " + json.loads(body)["access_token"]}
    pkg = env("PLAY_PACKAGE", "org.wolkenfunk.app")
    today = dt.datetime.now(TZ).date()
    oldest = today - dt.timedelta(days=STORE_DAYS)
    for month in sorted({oldest.strftime("%Y%m"), today.strftime("%Y%m")}):
        name = quote(f"stats/installs/installs_{pkg}_{month}_overview.csv", safe="")
        status, body = http(f"https://storage.googleapis.com/storage/v1/b/pubsite_prod_{dev}/o/{name}?alt=media", auth)
        if status == 404:
            continue
        if status != 200:
            print(f"Google Play: HTTP {status} für die Berichte {month}"
                  + (" (Recht für Bulk-Berichte fehlt oder ist noch nicht aktiv)" if status == 403 else ""), file=sys.stderr)
            return
        text = body.decode("utf-16") if body[:2] in (b"\xff\xfe", b"\xfe\xff") else body.decode("utf-8-sig")
        for row in csv.DictReader(io.StringIO(text)):
            def num(*cols):
                for col in cols:
                    if (row.get(col) or "").strip():
                        return int(float(row[col]))
                return None
            date = row["Date"]
            if dt.date.fromisoformat(date) < oldest:
                continue
            # Google rechnet die letzten Tage noch nach, deshalb wird überschrieben.
            f, rec = store_file(folder, date)
            rec["play"] = {k: v for k, v in {
                "installs": num("Daily User Installs", "Install events", "Daily Device Installs"),
                "updates": num("Update events", "Daily Device Upgrades"),
                "active": num("Active Device Installs")}.items() if v is not None}
            folder.mkdir(parents=True, exist_ok=True)
            f.write_text(json.dumps(rec, indent=1, sort_keys=True))


def os_of(ua):
    for name, rx in (("Android", r"Android"), ("iPhone/iPad", r"iPhone|iPad"), ("Windows", r"Windows"),
                     ("macOS", r"Macintosh|Mac OS X"), ("Linux", r"Linux|X11")):
        if re.search(rx, ua):
            return name
    return "andere"


def channel_of(path, ua):
    """Kanal einer Installationsdatei, oder None für Update-Dateien des Desktop-Updaters."""
    if "electron-builder" in ua or path.endswith(".zip"):
        return None
    if path.endswith(".deb"):
        return "apt" if "APT-HTTP" in ua else "deb"
    for ext, ch in ((".exe", "windows"), (".dmg", "mac"), (".AppImage", "appimage"),
                    (".apk", "android"), (".flatpakref", "flatpak")):
        if path.endswith(ext):
            return ch
    return None


def analyse(own_ip, lines):
    days = collections.defaultdict(lambda: {
        "visit": collections.defaultdict(lambda: {"pages": collections.Counter(), "refs": set(), "marker": False, "os": ""}),
        "dl": collections.defaultdict(set), "upd": collections.defaultdict(set), "upd_dl": collections.Counter(),
        "preview": collections.Counter(), "bots": set()})
    first = None
    for line in lines:
        m = LINE.match(line)
        if not m:
            continue
        ip, stamp, meth, path, status, ref, ua = m.groups()
        when = dt.datetime.strptime(stamp, "%d/%b/%Y:%H:%M:%S %z").astimezone(TZ)
        first = when if first is None or when < first else first
        try:
            if ip == own_ip or not ipaddress.ip_address(ip).is_global:
                continue
        except ValueError:
            continue
        day = days[when.date().isoformat()]
        path = path.split("?", 1)[0]
        top = path.split("/")[1] if path.count("/") >= 2 else ""
        pkg = top in PKG_DIRS or path == "/latest.json"
        for name, rx in PREVIEW:
            if rx.search(ua) and not pkg:
                day["preview"][name] += 1
                break
        if meth != "GET":
            continue
        ok = status in ("200", "206", "304")
        if pkg:
            for ch, rx in UPDATER.items():
                need = UPDATER_UA[ch]
                if rx.match(path) and ok and any(n in ua for n in ([need] if isinstance(need, str) else need)):
                    day["upd"][ch].add((ip, ua))
            if INSTALLER.search(path) and status in ("200", "206"):
                ch = channel_of(path, ua)
                if ch and not BOT.search(ua.replace("APT-HTTP", "")):
                    host = urlsplit(ref).hostname or ""
                    linked = bool(host) and not any(host == h or host.endswith("." + h) for h in OWN_HOSTS + ("pkg.wolkenfunk.org",))
                    day["dl"][ch].add((ip, ua, path, linked))
                elif ch is None and "electron-builder" in ua:
                    day["upd_dl"][top] += 1
            continue
        if BOT.search(ua):
            day["bots"].add((ip, ua))
            continue
        if not ok:
            continue
        v = day["visit"][(ip, ua)]
        if path in MARKERS:
            v["marker"] = True
        elif path.endswith("/") or path.endswith(".html"):
            v["pages"][PAGES.get(path, "andere")] += 1
            v["os"] = os_of(ua)
            host = urlsplit(ref).hostname or ""
            if host and not any(host == h or host.endswith("." + h) for h in OWN_HOSTS):
                v["refs"].add(host.removeprefix("www."))
    return first, days


def summarize(days, first):
    """Tagessummen; dazu je Tag die Zahl verschiedener Besucher und Installationen der letzten 7 Tage."""
    today = dt.datetime.now(TZ).date()
    first_full = (first.date() + dt.timedelta(days=1)) if first else today
    humans = {d: {k for k, v in x["visit"].items() if v["marker"] and v["pages"]} for d, x in days.items()}
    out = {}
    for d, x in sorted(days.items()):
        date = dt.date.fromisoformat(d)
        if date < first_full:
            continue
        # Wer an einem Tag Dateien für drei oder mehr Plattformen holt, ist ein Prüfprogramm.
        chans = collections.defaultdict(set)
        for ch, s in x["dl"].items():
            for ip, ua, _, _ in s:
                chans[(ip, ua)].add(ch)
        grabbers = {k for k, c in chans.items() if len(c) >= 3}
        humans[d] -= grabbers
        hv = [x["visit"][k] for k in humans[d]]
        # Ein Download zählt, wenn er von einem Besucher der Seite kommt, von einem Link auf einer
        # anderen Seite oder von APT; andere Abrufe der Dateien sind fast immer Programme.
        dl = {ch: len({(ip, ua, p) for ip, ua, p, linked in s if (ip, ua) not in grabbers
                       and ((ip, ua) in humans[d] or linked or ch == "apt")})
              for ch, s in x["dl"].items()}
        rec = {
            "date": d, "partial": date >= today,
            "visitors": len(hv),
            "pageviews": sum(sum(v["pages"].values()) for v in hv),
            "pages": dict(sum((v["pages"] for v in hv), collections.Counter())),
            "referrers": dict(collections.Counter(r for v in hv for r in v["refs"])),
            "os": dict(collections.Counter(v["os"] for v in hv)),
            "downloads": {ch: n for ch, n in dl.items() if n},
            "active": {ch: len(s) for ch, s in x["upd"].items()},
            "update_downloads": dict(x["upd_dl"]),
            "previews": dict(x["preview"]),
            "bots": len(x["bots"]),
        }
        week = [(date - dt.timedelta(days=i)).isoformat() for i in range(7)]
        if date - dt.timedelta(days=6) >= first_full and all(w in days for w in week):
            rec["visitors_7d"] = len(set().union(*(humans[w] for w in week)))
            rec["active_7d"] = {ch: len(set().union(*(days[w]["upd"].get(ch, set()) for w in week)))
                                for ch in UPDATER}
        out[d] = rec
    return out


def store(summary, folder):
    folder.mkdir(parents=True, exist_ok=True)
    for d, rec in summary.items():
        f = folder / f"{d}.json"
        if f.exists():
            old = json.loads(f.read_text())
            # Ein fertiger Tag wird nur von einem ebenso fertigen überschrieben, der 7-Tage-Werte
            # nicht verliert (die ältesten Tage im Protokoll haben keine mehr).
            if not old.get("partial") and (rec["partial"] or ("visitors_7d" in old and "visitors_7d" not in rec)):
                continue
        f.write_text(json.dumps(rec, ensure_ascii=False, indent=1, sort_keys=True))


def load(folder):
    return [json.loads(f.read_text()) for f in sorted(folder.glob("*.json"))]


def total(recs, key):
    c = collections.Counter()
    for r in recs:
        c.update(r.get(key, {}))
    return c


def store_installs(st):
    return sum(st.get(s, {}).get("installs", 0) for s in ("appstore", "play"))


def report(recs, stores, path):
    e = html.escape
    recs = recs[-60:]
    full = [r for r in recs if not r["partial"]]
    last7, prev7 = full[-7:], full[-14:-7]
    last30 = recs[-30:]  # mit dem laufenden Tag
    latest = next((r for r in reversed(full) if "active_7d" in r), None)

    def s(rs, k):
        return sum(r[k] for r in rs)

    def dls(rs):
        return sum(sum(r["downloads"].values()) for r in rs)

    def delta(a, b):
        if not b:
            return ""
        p = round((a - b) * 100 / b)
        return f'<span class="d {"up" if p >= 0 else "dn"}">{"+" if p >= 0 else "−"}{abs(p)} % zur Vorwoche</span>'

    def bars(counter, label=lambda k: k, n=10):
        items = counter.most_common(n)
        if not items:
            return '<p class="empty">Noch nichts.</p>'
        top = items[0][1]
        return "".join(f'<div class="row"><span class="k">{e(label(k))}</span><span class="bar"><i style="width:{v * 100 / top:.1f}%"></i></span><span class="v">{v}</span></div>'
                       for k, v in items)

    today = dt.datetime.now(TZ).date()
    st_by = {x["date"]: x for x in stores}

    def st_sum(start, end):  # Tage vor heute, z. B. 1..7 = die letzten sieben fertigen Tage
        return sum(store_installs(st_by.get((today - dt.timedelta(days=i)).isoformat(), {})) for i in range(start, end + 1))

    st30 = collections.Counter()
    for x in stores:
        if (today - dt.date.fromisoformat(x["date"])).days <= 30:
            for src in ("appstore", "play"):
                for k, v in x.get(src, {}).items():
                    if (src, k) in STORE_LABELS:
                        st30[STORE_LABELS[(src, k)]] += v
    play_active = next(((x["date"], x["play"]["active"]) for x in reversed(stores) if "active" in x.get("play", {})), None)
    has = {src for x in stores for src in ("appstore", "play") if src in x}
    notes = []
    if play_active:
        notes.append(f"Google Play, Geräte mit installierter App am {dt.date.fromisoformat(play_active[0]).strftime('%d.%m.')}: {play_active[1]}")
    notes += [f"{n}: noch keine Berichte" for src, n in (("appstore", "App Store"), ("play", "Google Play")) if src not in has]
    stores_html = (bars(+st30) if +st30 else '<p class="empty">Noch nichts.</p>') + "".join(f'<p class="empty">{e(n)}</p>' for n in notes)

    act7 = sum(latest["active_7d"].values()) if latest else 0
    kpis = [("Besucher, letzte 7 Tage", (latest or {}).get("visitors_7d", s(last7, "visitors")),
             delta(s(last7, "visitors"), s(prev7, "visitors")), "verschiedene Besucher" if latest else "Summe der Tage"),
            ("Downloads, letzte 7 Tage", dls(last7), delta(dls(last7), dls(prev7)), "Installationsdateien"),
            ("Aktive Installationen", act7, "", "fragten in 7 Tagen nach Updates (Schätzung, ohne Handys aus den Stores)"),
            ("Aus den Stores, letzte 7 Tage", st_sum(1, 7), delta(st_sum(1, 7), st_sum(8, 14)),
             "neu installiert, App Store und Google Play (1 bis 3 Tage Verzug)")]
    chart = json.dumps([[r["date"], r["visitors"], sum(r["downloads"].values()), r["partial"]] for r in recs])
    rows = "".join(
        f'<tr><td>{WEEKDAYS[dt.date.fromisoformat(r["date"]).weekday()]} {dt.date.fromisoformat(r["date"]).strftime("%d.%m.")}{" (bis jetzt)" if r["partial"] else ""}</td>'
        f'<td>{r["visitors"]}</td><td>{r["pageviews"]}</td><td>{sum(r["downloads"].values())}</td>'
        f'<td>{store_installs(st_by[r["date"]]) if r["date"] in st_by else "–"}</td>'
        f'<td>{sum(r["active"].values())}</td><td>{e(", ".join(f"{k} {v}" for k, v in sorted(r["referrers"].items(), key=lambda x: -x[1])[:3]))}</td></tr>'
        for r in reversed(recs[-21:]))
    stand = dt.datetime.now(TZ).strftime("%d.%m.%Y, %H:%M")
    page = TEMPLATE.format(
        stand=stand, days=len(full),
        kpis="".join(f'<div class="kpi"><b>{v}</b><span>{e(t)}</span>{d}<small>{e(h)}</small></div>' for t, v, d, h in kpis),
        chart=chart,
        refs=bars(total(last30, "referrers")),
        dls=bars(total(last30, "downloads"), lambda k: CHANNELS.get(k, k)),
        active=bars(collections.Counter(latest["active_7d"]) if latest else collections.Counter(), lambda k: CHANNELS.get(k, k)),
        pages=bars(total(last30, "pages")),
        os=bars(total(last30, "os")),
        previews=bars(total(last30, "previews")),
        stores=stores_html,
        rows=rows)
    path.write_text(page)


WEEKDAYS = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

TEMPLATE = """<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Wolkenfunk Besucher</title>
<style>
/* VOICE nüchtern, wie ein Zeitungsgrafik-Kasten. IDEA ein Wetterbericht für die Seite.
   PICTURE Balken je Tag: Besucher und Downloads. COLOUR Wolkenfunk-Blau, ein Akzent für Downloads.
   TYPE Systemschrift, große Zahlen. LAYOUT Kennzahlen, Verlauf, dann die Aufschlüsselungen. */
:root{{color-scheme:light dark;--bg:light-dark(#f7f9fc,#0c1424);--card:light-dark(#fff,#132038);--ink:light-dark(#0c1424,#e8eefa);
--mute:light-dark(#5b6b84,#9aabc6);--blue:#1f6feb;--acc:light-dark(#d9480f,#ff8a4c);--line:light-dark(#e3e8f0,#22314d)}}
:root[data-theme=light]{{color-scheme:light}}:root[data-theme=dark]{{color-scheme:dark}}
*{{box-sizing:border-box;min-width:0}}
body{{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif;overflow-x:clip}}
main{{max-width:1100px;margin:0 auto;padding:clamp(20px,4vw,48px) max(4vw,16px)}}
h1{{font-size:clamp(28px,4vw,40px);line-height:1.1;margin:0 0 4px}}h2{{font-size:17px;margin:0 0 12px}}
.sub{{color:var(--mute);margin:0 0 24px}}
.kpis{{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px;margin-bottom:16px}}
.kpi,.card{{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:16px 18px}}
.kpi b{{display:block;font-size:clamp(32px,5vw,44px);line-height:1;color:var(--blue)}}.kpi span{{display:block;margin-top:6px;font-weight:600}}
.kpi small{{display:block;color:var(--mute);font-size:13px}}.d{{font-size:13px;font-weight:600}}.up{{color:#1a7f37}}.dn{{color:var(--acc)}}
.fig{{position:relative;height:240px}}.fig svg{{position:absolute;inset:0;width:100%;height:100%}}
.legend{{display:flex;gap:16px;font-size:13px;color:var(--mute);margin-top:8px}}.legend i{{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:6px}}
.grid{{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:12px;margin:12px 0}}
.row{{display:grid;grid-template-columns:minmax(0,11em) 1fr 3em;gap:8px;align-items:center;font-size:14px;padding:3px 0}}
.k{{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}}.v{{text-align:right;font-variant-numeric:tabular-nums}}
.bar{{height:10px;background:var(--line);border-radius:5px;overflow:hidden}}.bar i{{display:block;height:100%;background:var(--blue)}}
.empty{{color:var(--mute);font-size:14px;margin:0}}
.scroll{{overflow-x:auto}}table{{border-collapse:collapse;width:100%;font-size:14px}}th,td{{padding:6px 8px;border-bottom:1px solid var(--line);text-align:right;white-space:nowrap}}
th:first-child,td:first-child,th:last-child,td:last-child{{text-align:left}}td:last-child{{white-space:normal;color:var(--mute)}}
details{{color:var(--mute);font-size:14px;margin-top:16px}}summary{{cursor:pointer;font-weight:600;color:var(--ink)}}
</style></head><body><main>
<h1>Besucher von wolkenfunk.org</h1>
<p class="sub">Stand {stand} · aus den Protokollen des Webservers, ohne Skript und Cookies · {days} vollständige Tage</p>
<div class="kpis">{kpis}</div>
<div class="card"><h2>Die letzten Tage</h2><div class="fig"><svg id="c" role="img" aria-label="Besucher und Downloads pro Tag"></svg></div>
<div class="legend"><span><i style="background:var(--blue)"></i>Besucher</span><span><i style="background:var(--acc)"></i>Downloads</span></div></div>
<div class="grid">
<div class="card"><h2>Woher sie kommen (30 Tage mit heute)</h2>{refs}</div>
<div class="card"><h2>Downloads nach Plattform (30 Tage mit heute)</h2>{dls}</div>
<div class="card"><h2>Aktive Installationen (7 Tage)</h2>{active}</div>
<div class="card"><h2>Aus den Stores (30 Tage)</h2>{stores}</div>
<div class="card"><h2>Aufgerufene Seiten (30 Tage mit heute)</h2>{pages}</div>
<div class="card"><h2>Systeme der Besucher (30 Tage mit heute)</h2>{os}</div>
<div class="card"><h2>Link-Vorschauen, also geteilte Links (30 Tage mit heute)</h2>{previews}</div>
</div>
<div class="card"><h2>Tag für Tag</h2><div class="scroll"><table><thead><tr><th>Tag</th><th>Besucher</th><th>Seiten</th><th>Downloads</th><th>Stores</th><th>Update-Abfragen</th><th>Herkunft</th></tr></thead><tbody>{rows}</tbody></table></div></div>
<details><summary>Wie gezählt wird</summary><p>Besucher sind verschiedene Paare aus Adresse und Browser pro Tag, die eine Seite und das Stylesheet geladen haben; so fallen die meisten Bots heraus. Werbeblocker ändern daran nichts. Mehrere Leute hinter einem Anschluss zählen einmal. Downloads zählen je Besucher und Datei einmal am Tag. Aktive Installationen sind Adressen, die in 7 Tagen nach Updates gefragt haben (Desktop-Updater, APT, Flatpak); Android und iPhone aus den Stores fehlen hier. Unsere eigenen Abrufe sind ausgenommen. Gespeichert werden nur Tagessummen. Die Store-Zahlen stammen aus den Tagesberichten von App Store Connect und Google Play: neue Installationen und Updates, beim App Store auch erneute Downloads auf ein Gerät; „Stores“ in der Tabelle zählt nur die neuen.</p></details>
</main>
<script>{{
const data={chart};
const s=document.getElementById('c');
const draw=()=>{{const W=s.clientWidth,H=s.clientHeight,pad=24,n=data.length;if(!n){{s.innerHTML='';return}}
const max=Math.max(1,...data.map(d=>Math.max(d[1],d[2])));const bw=(W-pad)/n;const y=v=>H-20-(H-34)*v/max;
let g='';for(const t of [0,.5,1]){{const v=Math.round(max*t);g+=`<line x1="${{pad}}" x2="${{W}}" y1="${{y(v)}}" y2="${{y(v)}}" stroke="var(--line)"/><text x="0" y="${{y(v)+4}}" font-size="11" fill="var(--mute)">${{v}}</text>`}}
data.forEach((d,i)=>{{const x=pad+i*bw,w=Math.max(2,bw*.42);const op=d[3]?.45:1;
g+=`<rect x="${{x+bw*.06}}" y="${{y(d[1])}}" width="${{w}}" height="${{H-20-y(d[1])}}" fill="var(--blue)" opacity="${{op}}"><title>${{d[0]}}: ${{d[1]}} Besucher</title></rect>`;
g+=`<rect x="${{x+bw*.06+w}}" y="${{y(d[2])}}" width="${{w}}" height="${{H-20-y(d[2])}}" fill="var(--acc)" opacity="${{op}}"><title>${{d[0]}}: ${{d[2]}} Downloads</title></rect>`;
const step=Math.ceil(n/(W<520?5:10));if(i%step===0)g+=`<text x="${{x+bw/2}}" y="${{H-4}}" font-size="11" text-anchor="middle" fill="var(--mute)">${{d[0].slice(8,10)}}.${{d[0].slice(5,7)}}.</text>`}});
s.innerHTML=g}};
const ro=new ResizeObserver(draw);ro.observe(s);
}}</script></body></html>
"""


def main():
    folder = Path(env("STATS_DIR", str(Path.home() / ".local/share/wolkenfunk-stats")))
    if "--report" not in sys.argv:
        own, lines = fetch()
        first, days = analyse(own, lines)
        store(summarize(days, first), folder / "days")
        for source in (appstore, play):
            try:
                source(folder / "stores")
            except Exception as err:  # Store-Zahlen sind ein Zusatz, der Bericht entsteht trotzdem
                print(f"{source.__name__}: {err!r}", file=sys.stderr)
    recs = load(folder / "days")
    stores = load(folder / "stores")
    report(recs, stores, folder / "index.html")
    last = next((r for r in reversed(recs) if not r["partial"]), None)
    if last:
        print(f"{last['date']}: {last['visitors']} Besucher, {sum(last['downloads'].values())} Downloads, "
              f"{sum(last['active'].values())} Update-Abfragen → {folder / 'index.html'}")


if __name__ == "__main__":
    main()
