#!/usr/bin/env python3
"""Erzeugt flows.html und flows.md aus den JSON-Dateien in flows/.

Aufruf:  python3 scripts/build-flows-seite.py          (schreibt beide Dateien)
         python3 scripts/build-flows-seite.py --check  (prueft, ob sie aktuell sind)

Aus den JSONs kommen: eingebettetes JSON, Credentials, Platzhalter.
Von Hand gepflegt (unten): Beschreibung, Status, Voraussetzungen, Aktivierungsschritte.
Das Seitengeruest (CSS, Kapitel-Navigation) wird aus 05-automatisierungen.html uebernommen.
"""
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STAND = "2026-12-08"
SHELL = ROOT / "05-automatisierungen.html"

ERPROBT = "Referenz-erprobt"
SCAFFOLD = "Scaffold"
NEU = "Schema-validiert (ungetestet)"

VO_MEMBERS = "In der VO-Basiskonfiguration: api.getmembers=alle"
VO_EVENTS = "In der VO-Basiskonfiguration: api.events.alledaten=ja"

PLATZHALTER = {
    "BASIS_DOMAIN": "Basis-Domain eures Kreises, z. B. wj-musterstadt.de",
    "CLOUD_SUBDOMAIN": "Subdomain-Label eurer Nextcloud, meist cloud",
    "FLOW_SUBDOMAIN": "Subdomain-Label eurer n8n-Instanz, meist flow",
    "KREIS_NAME": "Voller Name eures Kreises",
    "SMTP_FROM": "Absenderadresse für Flow-Mails",
    "VO_API_URL": "Adresse eurer VereinOnline-Instanz mit https:// und Slash am Ende",
    "NC_BOT_USER": "Benutzername eures Nextcloud-Bot-Users",
    "TALK_ZIEL_TOKEN": "Raum-Token des Talk-Raums für Team-Nachrichten (aus der URL /call/<token>)",
    "TALK_VORSTAND_TOKEN": "Raum-Token eines Talk-Raums nur für den Vorstand",
    "NC_VORSTAND_ORDNER": "Vorstandsordner in Nextcloud aus Sicht des Bot-Users, ohne Leerzeichen",
    "NC_PROTOKOLL_VORLAGE": "Pfad zur Protokoll-Vorlage mit Dateiendung, ohne Leerzeichen",
    "LLM_API_URL": "Optional: OpenAI-kompatibler Endpunkt, volle URL bis /chat/completions",
    "LLM_MODELL": "Optional: Modellname zu diesem Endpunkt",
    "DATENSCHUTZ_URL": "Link auf eure Datenschutzhinweise",
    "CORS_ALLOWLIST": "Adressen eurer Websites mit https://, durch Komma getrennt",
    "VO_INTERESSENTEN_GRUPPE_ID": "Nummer eurer VO-Gruppe für Interessierte von der Website",
    "VO_NEWSLETTER_GRUPPE_ID": "Nummer eurer VO-Newsletter-Gruppe",
    "KONTAKT_EMAIL": "Funktionsadresse des Vorstands",
    "DIGITAL_EMAIL": "Funktionsadresse eures Digital-Ressorts",
    "STADT": "Stadt oder Region für die Presse-Stichwörter",
}

CREDENTIALS = {
    "VO Header Auth (Lese-User)": ("Header Auth", "VereinOnline-Token eines Service-Users, der nur lesen darf (Header Authorization)"),
    "VO Header Auth (Write-User)": ("Header Auth", "VereinOnline-Token eines Service-Users, der nur anmelden und Kontakte anlegen darf"),
    "Nextcloud Bot-User": ("Basic Auth", "Bot-User mit App-Token, ohne Admin-Rechte, Mitglied in den Ziel-Räumen"),
    "Flow SMTP": ("SMTP", "Postfach eurer Absenderadresse"),
    "LLM API (Bearer)": ("Header Auth", "Nur für die KI-Texte: Header Authorization, Wert Bearer und euer API-Schlüssel"),
}


def flow(datei, titel, status, zweck, schritte, braucht=(), hinweis=""):
    return dict(datei=datei, titel=titel, status=status, zweck=zweck,
                schritte=schritte, braucht=list(braucht), hinweis=hinweis)


GRUPPEN = [
    ("website", "Website, Formulare und Kontakte", [
        flow("bestand/01-event-anmeldung-website.json", "Event-Anmeldung von der Website", ERPROBT,
             "Anmeldungen aus eurem Website-Formular landen direkt in VereinOnline. Passt die E-Mail-Adresse zu einem Mitglied, wird dessen Datensatz angemeldet, sonst wird ein Gast angelegt.",
             ["Write-Service-User in VO nur mit den Rechten Mitglieder lesen und anmelden anlegen (Kapitel 04).",
              "Einmal mit falschem Token testen, damit ihr den stillen Anonym-Fallback der VO-API kennt.",
              "Die Vorlage prüft nicht, ob die anmeldende Person die Adresse wirklich besitzt. Ergänzt das oder entscheidet bewusst dagegen.",
              "Website-Formular auf https://<FLOW_SUBDOMAIN>.<BASIS_DOMAIN>/webhook/event-anmeldung zeigen lassen.",
              "Einmal als Mitglied und einmal als Gast testen, Ergebnis in VO prüfen."],
             hinweis="Umlaute in Gastnamen können doppelt kodiert ankommen. Die Lösung steht in Kapitel 04, Abschnitt 3.4."),
        flow("bestand/02-erstkontakt-mitglied-werden-website.json", "Erstkontakt: Mitglied werden", ERPROBT,
             "Das Formular Mitglied werden schreibt Interessierte in eine VO-Gruppe. VereinOnline verschickt die Bestätigungsmail (Double-Opt-In), euer Digital-Ressort bekommt eine kurze Mail.",
             ["Interessenten-Gruppe in VO anlegen und Nummer notieren.",
              "Mit der eigenen Adresse testen, ob die Bestätigungsmail kommt.",
              "SMTP-Versand testen."]),
        flow("bestand/07-newsletter-anmeldung-website.json", "Newsletter-Anmeldung", ERPROBT,
             "Die Newsletter-Anmeldung auf der Website trägt die Adresse in eure VO-Newsletter-Gruppe ein. Die Bestätigung übernimmt VereinOnline.",
             ["Newsletter-Gruppe in VO anlegen und Nummer notieren.",
              "Double-Opt-In mit der eigenen Adresse testen."]),
        flow("bestand/08-kontaktformular-website.json", "Kontaktformular", ERPROBT,
             "Nimmt Nachrichten vom Website-Formular an, prüft Pflichtfelder, Datenschutz-Häkchen und ein verstecktes Spam-Feld und mailt sie an den Vorstand. Läuft ohne VereinOnline.",
             ["Prüfen, ob SPF und DKIM eures Mail-Anbieters den Versand abdecken.",
              "Testmail abschicken und den Spam-Ordner ansehen."]),
        flow("templates/02-lead-formular-events.json", "Kontakt-Formular für Messen und Auftritte", NEU,
             "Ein Formular für Stände und Veranstaltungen. Pro Anlass erzeugt ihr einen QR-Code mit dem Zusatz ?quelle=<anlass>. Jeder Kontakt kommt als Mail ans Team und als Zeile in eine n8n-Data-Table.",
             ["In n8n die Data Table wj-leads anlegen, alle Spalten vom Typ String: erfasst_am, quelle, name, unternehmen, email, telefon, interesse, nachricht.",
              "Formulartext, Auswahlliste bei Interesse und Datenschutz-Link anpassen.",
              "Workflow aktivieren und die Production-URL des Formulars aus dem Trigger-Node kopieren.",
              "Im Browser mit ?quelle=test absenden, Mail und Tabellenzeile prüfen. Ein Test mit curl schlägt fehl, weil Bots abgewiesen werden.",
              "Pro Anlass einen QR-Code auf die URL mit passendem quelle-Wert erzeugen.",
              "Festlegen, wann Einträge aus der Data Table und aus dem Postfach gelöscht werden."],
             braucht=["n8n mit Data Tables"],
             hinweis="Nachbau nach Beschreibung. Der Workflow, der auf der Referenz läuft, ließ sich nicht exportieren."),
    ]),
    ("events", "Events und Stammtisch", [
        flow("templates/01-talk-event-ankuendigung.json", "Neues Event im Talk ankündigen", ERPROBT,
             "Jedes neu angelegte VO-Event wird einmal im Talk-Raum angekündigt, mit Datum, Ort, Anmeldelink und fertigem WhatsApp-Link zum Weiterreichen.",
             ["Bot-User in den Ziel-Raum einladen.",
              "Titel-Ausschlussliste an eure Eventnamen anpassen.",
              "Aktivieren. Der erste Lauf merkt sich nur den Bestand und sendet nichts."],
             braucht=[VO_EVENTS],
             hinweis="Getestet am 17.08.2026 auf der Referenz-Instanz."),
        flow("bestand/03-event-reminder-7d-24h.json", "Event-Erinnerung 7 Tage und 24 Stunden vorher", ERPROBT,
             "Erinnert im Talk an Events mit mindestens einer Anmeldung, mit WhatsApp-Link zum Weiterreichen. Stammtische, abgesagte Events und Vorstandssitzungen bleiben außen vor.",
             ["Talk-Raum anlegen und Bot-User einladen.",
              "Titel-Ausschlussliste anpassen.",
              "Einmal manuell ausführen, dann aktivieren."],
             braucht=[VO_EVENTS],
             hinweis="Gegenüber der Referenz wurde in der Vorlage das Lesen der Uhrzeit robuster gemacht (VO liefert teils nur die Stunde)."),
        flow("templates/03-stammtisch-anmeldestand.json", "Stammtisch-Anmeldestand", NEU,
             "Meldet für jedes VO-Event mit Stammtisch im Titel dreimal den Anmeldestand: am Vorabend, kurz vor und zum Anmeldeschluss. Dazu ein WhatsApp-Text zum Antippen. Den Text kann optional eine KI schreiben. Ohne KI, bei Fehlern oder bei unbrauchbarer Antwort gilt ein fester Text.",
             ["Im Node Stammtisch-Fenster prüfen die CONFIG ansehen: Vorabend-Uhrzeit, Anmeldeschluss, optional eigene Räume und Rufnummern der Lokale.",
              "Zeitzone der n8n-Instanz auf Europe/Berlin stellen.",
              "Nur mit KI: Endpunkt und Modell eintragen und das Credential LLM API (Bearer) zuweisen. An den Anbieter gehen Titel, Uhrzeiten, Wochentag, Ort bzw. Lokalname und die Anfänge früherer Texte.",
              "Ohne KI: Platzhalter stehen lassen oder leeren. Meldet n8n beim Aktivieren ein fehlendes Credential, den Node KI-Text schreiben deaktivieren.",
              "Bot-User in den Raum einladen, mit einem Test-Stammtisch in VO alle drei Zeitpunkte durchspielen."],
             braucht=[VO_EVENTS, "Optional ein OpenAI-kompatibler KI-Anbieter"],
             hinweis="Ausgangspunkt ist ein Entwurf der Referenz-Instanz. Die Fassung hier wurde umgebaut und ist so noch nicht gelaufen. Reasoning-Modelle können die Parameter max_tokens und temperature ablehnen oder alle Tokens zum Nachdenken verbrauchen; dann erscheint der feste Text."),
        flow("bestand/05-foto-drop-manuell.json", "Foto-Ordner auf Zuruf", ERPROBT,
             "Über ein kleines Formular entsteht ein Upload-Ordner in Nextcloud. Gäste können hochladen, aber nichts ansehen. Der Link kommt mit WhatsApp-Vorlage in den Talk.",
             ["Ordner 09_Fotos für den Bot-User anlegen.",
              "Hinweistext der Freigabe anpassen.",
              "Aktivieren und die Formular-URL an die Foto-Verantwortlichen geben."],
             braucht=["Ordner 09_Fotos mit Schreibrecht für den Bot-User"]),
        flow("bestand/06-foto-drop-nach-event.json", "Foto-Ordner automatisch nach dem Event", ERPROBT,
             "Wie der Foto-Ordner auf Zuruf, nur automatisch: bei eintägigen Events 2 Stunden nach Beginn, bei mehrtägigen 30 Minuten vorher.",
             ["Zuerst die Variante auf Zuruf zum Laufen bringen.",
              "Titel-Ausschlussliste anpassen.",
              "Mit einem Test-Event in VO prüfen."],
             braucht=[VO_EVENTS, "Ordner 09_Fotos mit Schreibrecht für den Bot-User"]),
        flow("templates/08-feedback-nach-event.json", "Feedback nach Events, anonym", NEU,
             "Rund 24 Stunden nach einem Event bekommt das Orga-Team einen Formular-Link zum Weiterreichen. Die Antworten landen ohne Namen in einer Data Table. Montags geht eine Zusammenfassung an den Vorstand.",
             ["In n8n die Data Table wj-feedback anlegen, alle Spalten vom Typ String: event, bewertung, gut, aendern.",
              "Titel-Ausschlussliste im Node Fällige Events anpassen.",
              "Aktivieren und prüfen, ob die Production-URL des Formulars auf /form/wj-feedback endet.",
              "Im Browser eine Testantwort mit ?event=test abschicken, Tabelle prüfen, den Montags-Strang einmal manuell ausführen.",
              "Testzeile wieder löschen."],
             braucht=[VO_EVENTS, "n8n mit Data Tables", "Talk-Raum für das Orga-Team und Raum für den Vorstand"],
             hinweis="Der Workflow speichert keinen Namen und keine IP-Adresse und legt keine Ausführungsprotokolle ab, deshalb seht ihr auch Fehler nicht in der Ausführungsliste. Jede Zeile der Tabelle hat einen Zeitstempel, und euer Webserver führt unabhängig davon Zugriffsprotokolle. Da VO keine verlässliche Endzeit liefert, wird ab Beginn des letzten Veranstaltungstags gerechnet."),
        flow("bestand/12-event-marketing-generator-scaffold.json", "Marketing-Entwürfe zu neuen Events", SCAFFOLD,
             "Gerüst: erkennt neue Events und meldet sie im Talk. Die Texterzeugung ist noch nicht gebaut.",
             ["KI-Anbieter und Tonalität festlegen.",
              "TODOs im Code-Node ausbauen, erst dann aktivieren."],
             braucht=[VO_EVENTS]),
    ]),
    ("mitglieder", "Mitglieder", [
        flow("bestand/04-montagsdigest-geburtstage-jubilaeen.json", "Montags: Geburtstage und Jubiläen", ERPROBT,
             "Jeden Montag eine Talk-Nachricht mit den Geburtstagen und Mitgliedsjubiläen der nächsten 7 Tage. Gibt es keine, wird nichts gesendet.",
             ["Ziel-Raum bewusst intern wählen, es geht um personenbezogene Daten.",
              "Prüfen, ob die Mitgliederzahl aus der API zur VO-Oberfläche passt."],
             braucht=[VO_MEMBERS]),
        flow("templates/04-datenpflege-reminder.json", "Datenpflege-Erinnerung", NEU,
             "Am 1. März und 1. September bekommt der Vorstand eine Liste, bei wem Geburtstag, Aufnahmedatum oder E-Mail-Adresse fehlen oder offensichtlich falsch sind, nach Feld sortiert. Mitglieder werden nicht angeschrieben.",
             ["Pflichtfelder in der Liste PFLICHT im Node Lücken suchen festlegen.",
              "Vorstands-Raum anlegen und Bot-User einladen.",
              "Einmal manuell ausführen und die Liste stichprobenartig mit VO vergleichen. Achtet darauf, ob nur Mitglieder erscheinen: Die Vorlage filtert auf die Rolle Mitglied."],
             braucht=[VO_MEMBERS, "Lese-User darf die Felder geburtstag, aufnahmemitglied, g_email und p_email sehen"]),
        flow("templates/06-alumni-vorschau.json", "Wer wird dieses Jahr 40?", NEU,
             "Am 1. jedes Monats ein Bericht an den Vorstand: welche Mitglieder im laufenden Jahr 40 werden, mit kurzer Checkliste zur Verabschiedung. Es wird nichts geändert. Ohne Treffer kommt keine Nachricht.",
             ["Rollenname Mitglied im Node VO GetMembers an eure VO anpassen.",
              "Vorstands-Raum anlegen und Bot-User einladen.",
              "Einmal manuell ausführen und die Namen mit VO vergleichen."],
             braucht=[VO_MEMBERS, "Lese-User darf das Feld geburtstag sehen"]),
        flow("bestand/10-neumitglieder-welcome-scaffold.json", "Neue Interessierte begrüßen", SCAFFOLD,
             "Gerüst: meldet neue Interessierte aus VO im Talk. Die mehrstufige Begrüßung ist noch nicht gebaut.",
             ["Texte vom Vorstand abnehmen lassen.",
              "TODOs im Code-Node ausbauen."],
             braucht=[VO_MEMBERS]),
        flow("bestand/09-vo-nc-sync-scaffold.json", "VereinOnline zu Nextcloud abgleichen", SCAFFOLD,
             "Gerüst für den Abgleich: meldet neue aktive Mitglieder im Talk. Konten werden noch nicht automatisch angelegt.",
             ["Vorstandsbeschluss für automatische Konten einholen.",
              "Wochenlang nur berichten lassen, bevor etwas geschrieben wird.",
              "Das Deaktivieren von Konten nur mit Bestätigung durch einen Menschen bauen."],
             braucht=[VO_MEMBERS, "Für den Ausbau ein eigenes Nextcloud-Admin-Credential"]),
        flow("bestand/11-aktivierungs-score-scaffold.json", "Aktivierungs-Score", SCAFFOLD,
             "Gerüst: schickt quartalsweise die Zahl der Mitglieder. Die eigentliche Bewertung ist noch nicht gebaut.",
             ["Mit dem Vorstand festlegen, was gemessen werden soll.",
              "TODOs im Code-Node ausbauen."],
             braucht=[VO_MEMBERS]),
    ]),
    ("vorstand", "Vorstand und Öffentlichkeit", [
        flow("templates/07-sitzungsordner-protokoll.json", "Sitzungsordner und Protokoll-Vorlage", NEU,
             "24 Stunden vor einer Sitzung entsteht ein Ordner mit Datum und Titel, die Protokoll-Vorlage wird hineinkopiert und der Link zum Dokument geht in den Talk. Vorhandene Dateien werden nicht überschrieben.",
             ["In Nextcloud den Ordner <NC_VORSTAND_ORDNER>/Sitzungen und die Vorlage <NC_PROTOKOLL_VORLAGE> anlegen.",
              "Bot-User Schreibrecht auf den Vorstandsordner geben.",
              "Im Node Sitzungen erkennen die Liste GREMIEN prüfen. Das Muster trifft Titel mit sitzung, vorstand oder AK. Sollen Arbeitskreise eigene Ordner und Räume bekommen, ergänzt Einträge davor.",
              "Mit einem Test-Event in VO prüfen, das in weniger als 24 Stunden beginnt."],
             braucht=[VO_EVENTS, "Nextcloud Office (Collabora), wenn der Link direkt zum Bearbeiten führen soll"],
             hinweis="Die Erinnerung an fehlende Protokolle nach der Sitzung ist nicht enthalten. Die WebDAV-Befehle MKCOL, COPY und PROPFIND sind gegen eine echte Nextcloud noch nicht erprobt."),
        flow("templates/05-kennzahlen-snapshot.json", "Kennzahlen zur Mitgliederentwicklung", NEU,
             "Am 1. des Monats: Zahl der Mitglieder und Interessierten, Ein- und Austritte, Altersgruppen. Kurzbericht an den Vorstand und eine Zeile in einer CSV-Datei im Vorstandsordner. Die Datei enthält nur Zahlen.",
             ["Vorstandsordner anlegen, Bot-User Schreibrecht geben.",
              "Rollennamen Mitglied und Interessent in den beiden VO-Nodes an eure VO anpassen.",
              "Aktivieren. Ein- und Austritte erscheinen ab dem zweiten Monat, weil n8n den Vergleichsstand nur bei aktivem Workflow speichert.",
              "Die Zahlen des ersten Laufs mit der VO-Oberfläche vergleichen."],
             braucht=[VO_MEMBERS, "Lese-User darf das Feld geburtstag sehen"],
             hinweis="Fehlen plötzlich mehr als 30 Prozent der Mitglieder oder lässt sich die CSV nicht lesen, bricht der Lauf ab und schreibt nichts."),
        flow("bestand/13-presse-monitor-rss-scaffold.json", "Presse-Beobachtung", SCAFFOLD,
             "Gerüst: liest einen Google-Alerts-Feed und meldet Treffer im Talk. Ohne eingetragene Feed-Adresse passiert nichts.",
             ["Google Alert anlegen und die RSS-Adresse im Node eintragen.",
              "Stichwörter anpassen."]),
    ]),
]

STATUS_TEXT = {
    ERPROBT: "Läuft auf der Referenz-Installation produktiv oder wurde dort durchgehend getestet.",
    SCAFFOLD: "Gerüst mit offenen TODOs. Erst nach dem Ausbau aktivieren.",
    NEU: "Mit dem n8n-Validator geprüft und die Code-Logik mit erfundenen Beispieldaten lokal durchgespielt. Noch nie in n8n gelaufen. Vor dem Einsatz einmal komplett testen.",
}
STATUS_KLASSE = {ERPROBT: "ok", SCAFFOLD: "roh", NEU: "neu"}

IMPORT_SCHRITTE = [
    "Credentials in n8n unter genau den Namen aus der Tabelle unten anlegen.",
    "JSON herunterladen und die Platzhalter in spitzen Klammern per Suchen und Ersetzen durch eure Werte ersetzen. Der Konfigurator sammelt die Werte in einer Datei.",
    "In n8n Workflow importieren aus Datei wählen.",
    "In jedem Node mit Zugangsdaten das Credential prüfen. Nach einem Import zeigt n8n manchmal einen Haken, liefert aber Fehler 401; dann das Credential im Node neu auswählen.",
    "Einmal manuell testen, erst dann aktivieren. Beim Testen in einen eigenen Talk-Raum senden.",
]


def lade():
    flows = [f for _, _, liste in GRUPPEN for f in liste]
    vorhanden = {p.relative_to(ROOT / "flows").as_posix() for p in (ROOT / "flows").glob("*/*.json")}
    beschrieben = {f["datei"] for f in flows}
    if vorhanden != beschrieben:
        sys.exit(f"Beschreibung und Dateien passen nicht zusammen: ohne Text {vorhanden - beschrieben}, ohne Datei {beschrieben - vorhanden}")
    for f in flows:
        roh = (ROOT / "flows" / f["datei"]).read_text(encoding="utf-8")
        daten = json.loads(roh)
        f["json"] = roh
        f["id"] = f["datei"].replace("/", "-").removesuffix(".json")
        f["platzhalter"] = sorted(set(re.findall(r"<([A-Z][A-Z0-9_]{2,})>", roh)))
        f["credentials"] = sorted({c["name"] for n in daten["nodes"] for c in n.get("credentials", {}).values()})
        unbekannt = set(f["platzhalter"]) - set(PLATZHALTER)
        unbekannt |= set(f["credentials"]) - set(CREDENTIALS)
        if unbekannt:
            sys.exit(f"{f['datei']}: nicht beschrieben: {unbekannt}")
    return flows


def e(text):
    return html.escape(text, quote=True)


def liste_html(eintraege, tag="ul"):
    return f"<{tag}>" + "".join(f"<li>{e(x)}</li>" for x in eintraege) + f"</{tag}>"


def tabelle_html(kopf, zeilen):
    out = '<div class="table-scroll"><table><tr>' + "".join(f"<th>{k}</th>" for k in kopf) + "</tr>"
    out += "".join("<tr>" + "".join(f"<td>{z}</td>" for z in zeile) + "</tr>" for zeile in zeilen)
    return out + "</table></div>"


def flow_html(f):
    creds = ", ".join(f"<code>{e(c)}</code>" for c in f["credentials"]) or "keine"
    ph = " ".join(f"<code>&lt;{p}&gt;</code>" for p in f["platzhalter"]) or "keine"
    brauchen = [f"<li><b>Credentials:</b> {creds}</li>", f"<li><b>Platzhalter:</b> {ph}</li>"]
    brauchen += [f"<li>{e(b)}</li>" for b in f["braucht"]]
    hinweis = f"<blockquote>{e(f['hinweis'])}</blockquote>" if f["hinweis"] else ""
    name = f["datei"].split("/")[1]
    return f"""<article class="flow" id="{f['id']}">
<h3>{e(f['titel'])}</h3>
<p><span class="status {STATUS_KLASSE[f['status']]}">{f['status']}</span></p>
<p>{e(f['zweck'])}</p>
{hinweis}
<h4>Das braucht ihr</h4>
<ul>{''.join(brauchen)}</ul>
<h4>Aktivieren</h4>
{liste_html(f['schritte'], 'ol')}
<p class="aktionen"><a class="knopf" href="flows/{f['datei']}" download="{name}">{name} herunterladen</a>
<button type="button" class="knopf kopieren" data-ziel="code-{f['id']}">JSON kopieren</button></p>
<details><summary>JSON anzeigen</summary>
<pre><code id="code-{f['id']}">{html.escape(f['json'], quote=False)}</code></pre>
</details>
</article>
"""


CSS = """
  .flow { background: #fff; border: 1px solid var(--line); border-radius: 8px; padding: 1.2rem 1.3rem; margin-bottom: 1.2rem; }
  .flow h3 { margin-top: 0 !important; }
  .flow h4 { color: var(--blau); }
  .status { display: inline-block; font-size: .78rem; font-weight: 700; border-radius: 99px; padding: .1rem .7rem; border: 1px solid var(--line); }
  .status.ok { background: #dcf6ee; border-color: var(--tuerkis); }
  .status.neu { background: #fff3d6; border-color: #e0b44a; }
  .status.roh { background: var(--bg-soft); }
  .aktionen { display: flex; flex-wrap: wrap; gap: .6rem; margin-top: .8rem; }
  .knopf { font: inherit; font-size: .88rem; font-weight: 700; color: var(--blau); background: #fff; border: 1px solid var(--blau); border-radius: 8px; padding: .45rem .9rem; text-decoration: none; cursor: pointer; overflow-wrap: anywhere; }
  .knopf:hover { background: var(--bg-soft); }
  details summary { cursor: pointer; font-weight: 600; color: var(--blau); margin-bottom: .6rem; }
  details pre { max-height: 28rem; overflow: auto; }
  .flow li, .flow p { overflow-wrap: anywhere; }
"""

SCRIPT = """
<script>
document.querySelectorAll("button.kopieren").forEach(function (knopf) {
  knopf.addEventListener("click", function () {
    var text = document.getElementById(knopf.dataset.ziel).textContent;
    function fertig(ok) {
      knopf.textContent = ok ? "Kopiert" : "Kopieren ging nicht, bitte herunterladen";
      setTimeout(function () { knopf.textContent = "JSON kopieren"; }, 2500);
    }
    function ersatz() {
      var feld = document.createElement("textarea");
      feld.value = text;
      document.body.appendChild(feld);
      feld.select();
      var ok = false;
      try { ok = document.execCommand("copy"); } catch (err) {}
      document.body.removeChild(feld);
      fertig(ok);
    }
    if (navigator.clipboard) navigator.clipboard.writeText(text).then(function () { fertig(true); }, ersatz);
    else ersatz();
  });
});
</script>
"""


def baue_html(flows):
    shell = SHELL.read_text(encoding="utf-8")
    kopf = shell[: shell.index("<main>")]
    kopf = re.sub(r"<title>[^·<]*·", "<title>Flow-Vorlagen ·", kopf)
    kopf = re.sub(r"<h1>.*?</h1>", "<h1>Flow-Vorlagen für n8n</h1>", kopf, flags=re.S)
    kopf = kopf.replace(' class="active"', "").replace('<a href="flows.html">', '<a class="active" href="flows.html">')
    kopf = kopf.replace("</style>", CSS + "</style>")

    c = [f"<p>Stand: {STAND}. Alle {len(flows)} Flows des Standards zum Nachbauen, jeweils mit Beschreibung und JSON. Sie enthalten keine Zugangsdaten und keine echten Adressen, und alle sind beim Import inaktiv.</p>"]
    c.append("<h2>Übersicht</h2>")
    for anker, titel, liste in GRUPPEN:
        c.append(f'<h3><a href="#{anker}">{e(titel)}</a></h3>')
        c.append(tabelle_html(["Flow", "Status"], [[f'<a href="#{f["id"]}">{e(f["titel"])}</a>', f["status"]] for f in liste]))
    c.append("<h2>Status</h2>")
    c.append(tabelle_html(["Status", "Bedeutung"], [[s, e(t)] for s, t in STATUS_TEXT.items()]))
    c.append("<h2>So geht der Import</h2>")
    c.append(liste_html(IMPORT_SCHRITTE, "ol"))
    c.append('<p><a href="konfigurator.html">Zum Konfigurator</a> · <a href="04-vereinonline-anbindung.html">VereinOnline einrichten (Kapitel 04)</a></p>')
    c.append("<h2>Credentials</h2>")
    c.append(tabelle_html(["Name in n8n", "Typ", "Dahinter"], [[f"<code>{e(n)}</code>", t, e(d)] for n, (t, d) in CREDENTIALS.items()]))
    c.append("<h2>Platzhalter</h2>")
    c.append(tabelle_html(["Platzhalter", "Bedeutung"], [[f"<code>&lt;{p}&gt;</code>", e(t)] for p, t in PLATZHALTER.items()]))
    for anker, titel, liste in GRUPPEN:
        c.append(f'<h2 id="{anker}">{e(titel)}</h2>')
        c.extend(flow_html(f) for f in liste)

    fuss = f"""<footer>
  <div class="inner">WJ-Kreis-Digital-Standard · Referenz WJ Konstanz-Hegau · Stand {STAND} · Lizenz CC BY-SA 4.0 · <a href="https://michaelgajda.de">Michael Gajda</a> / WJ Konstanz-Hegau</div>
</footer>"""
    pager = '<div class="pager">\n<a href="05-automatisierungen.html">&larr; 05 Automatisierungen</a><span class="spacer"></span><a href="00-README.html">Zur Übersicht</a>\n</div>'
    return kopf + "<main>\n" + "\n".join(c) + "\n</main>\n\n" + pager + "\n\n" + fuss + "\n" + SCRIPT + "</body>\n</html>\n"


def md_text(text):
    # spitze Klammern wuerden im Markdown als HTML verschluckt
    return re.sub(r"(\S*<[A-Za-z_]+>[^\s,.]*)", r"`\1`", text)


def baue_md(flows):
    z = ["# Flow-Vorlagen für n8n", "",
         f"Stand: {STAND}. Alle {len(flows)} Flows des Standards. Die Web-Fassung [flows.html](flows.html) zeigt zusätzlich das JSON zum Kopieren.",
         "", "Diese Datei wird von `scripts/build-flows-seite.py` erzeugt, bitte nicht von Hand ändern.", "",
         "## Status", "", "| Status | Bedeutung |", "|---|---|"]
    z += [f"| {s} | {t} |" for s, t in STATUS_TEXT.items()]
    z += ["", "## So geht der Import", ""] + [f"{i}. {md_text(s)}" for i, s in enumerate(IMPORT_SCHRITTE, 1)]
    z += ["", "## Credentials", "", "| Name in n8n | Typ | Dahinter |", "|---|---|---|"]
    z += [f"| `{n}` | {t} | {d} |" for n, (t, d) in CREDENTIALS.items()]
    z += ["", "## Platzhalter", "", "| Platzhalter | Bedeutung |", "|---|---|"]
    z += [f"| `<{p}>` | {md_text(t)} |" for p, t in PLATZHALTER.items()]
    for _, titel, liste in GRUPPEN:
        z += ["", f"## {titel}"]
        for f in liste:
            z += ["", f"### {f['titel']}", "", f"**Status:** {f['status']}. **Datei:** [flows/{f['datei']}](flows/{f['datei']})", "", md_text(f["zweck"])]
            if f["hinweis"]:
                z += ["", f"> {md_text(f['hinweis'])}"]
            z += ["", "**Das braucht ihr**", "",
                  "- Credentials: " + (", ".join(f"`{c}`" for c in f["credentials"]) or "keine"),
                  "- Platzhalter: " + (" ".join(f"`<{p}>`" for p in f["platzhalter"]) or "keine")]
            z += [f"- {md_text(b)}" for b in f["braucht"]]
            z += ["", "**Aktivieren**", ""] + [f"{i}. {md_text(s)}" for i, s in enumerate(f["schritte"], 1)]
    return "\n".join(z) + "\n"


def main():
    flows = lade()
    ausgaben = {ROOT / "flows.html": baue_html(flows), ROOT / "flows.md": baue_md(flows)}
    for pfad, text in ausgaben.items():
        if re.search("[" + chr(0x2013) + chr(0x2014) + "]", text):
            sys.exit(f"{pfad.name}: Gedankenstrich im Text")
    if "{{" in ausgaben[ROOT / "flows.md"]:
        sys.exit("flows.md enthaelt {{ und wuerde den Jekyll-Build von GitHub Pages stoeren")
    if "--check" in sys.argv:
        alt = [p.name for p, t in ausgaben.items() if not p.exists() or p.read_text(encoding="utf-8") != t]
        sys.exit(f"Nicht aktuell: {', '.join(alt)}" if alt else 0)
    for pfad, text in ausgaben.items():
        pfad.write_text(text, encoding="utf-8")
        print(f"{pfad.name}: {len(flows)} Flows, {len(text)} Zeichen")


if __name__ == "__main__":
    main()
