# Flow-Vorlagen für n8n

Stand: 2026-12-08. Alle 21 Flows des Standards. Die Web-Fassung [flows.html](flows.html) zeigt zusätzlich das JSON zum Kopieren.

Diese Datei wird von `scripts/build-flows-seite.py` erzeugt, bitte nicht von Hand ändern.

## Status

| Status | Bedeutung |
|---|---|
| Referenz-erprobt | Läuft auf der Referenz-Installation produktiv oder wurde dort durchgehend getestet. |
| Scaffold | Gerüst mit offenen TODOs. Erst nach dem Ausbau aktivieren. |
| Schema-validiert (ungetestet) | Mit dem n8n-Validator geprüft und die Code-Logik mit erfundenen Beispieldaten lokal durchgespielt. Noch nie in n8n gelaufen. Vor dem Einsatz einmal komplett testen. |

## So geht der Import

1. Credentials in n8n unter genau den Namen aus der Tabelle unten anlegen.
2. JSON herunterladen und die Platzhalter in spitzen Klammern per Suchen und Ersetzen durch eure Werte ersetzen. Der Konfigurator sammelt die Werte in einer Datei.
3. In n8n Workflow importieren aus Datei wählen.
4. In jedem Node mit Zugangsdaten das Credential prüfen. Nach einem Import zeigt n8n manchmal einen Haken, liefert aber Fehler 401; dann das Credential im Node neu auswählen.
5. Einmal manuell testen, erst dann aktivieren. Beim Testen in einen eigenen Talk-Raum senden.

## Credentials

| Name in n8n | Typ | Dahinter |
|---|---|---|
| `VO Header Auth (Lese-User)` | Header Auth | VereinOnline-Token eines Service-Users, der nur lesen darf (Header Authorization) |
| `VO Header Auth (Write-User)` | Header Auth | VereinOnline-Token eines Service-Users, der nur anmelden und Kontakte anlegen darf |
| `Nextcloud Bot-User` | Basic Auth | Bot-User mit App-Token, ohne Admin-Rechte, Mitglied in den Ziel-Räumen |
| `Flow SMTP` | SMTP | Postfach eurer Absenderadresse |
| `LLM API (Bearer)` | Header Auth | Nur für die KI-Texte: Header Authorization, Wert Bearer und euer API-Schlüssel |

## Platzhalter

| Platzhalter | Bedeutung |
|---|---|
| `<BASIS_DOMAIN>` | Basis-Domain eures Kreises, z. B. wj-musterstadt.de |
| `<CLOUD_SUBDOMAIN>` | Subdomain-Label eurer Nextcloud, meist cloud |
| `<FLOW_SUBDOMAIN>` | Subdomain-Label eurer n8n-Instanz, meist flow |
| `<KREIS_NAME>` | Voller Name eures Kreises |
| `<SMTP_FROM>` | Absenderadresse für Flow-Mails |
| `<VO_API_URL>` | Adresse eurer VereinOnline-Instanz mit https:// und Slash am Ende |
| `<NC_BOT_USER>` | Benutzername eures Nextcloud-Bot-Users |
| `<TALK_ZIEL_TOKEN>` | Raum-Token des Talk-Raums für Team-Nachrichten (aus der URL `/call/<token>)` |
| `<TALK_VORSTAND_TOKEN>` | Raum-Token eines Talk-Raums nur für den Vorstand |
| `<NC_VORSTAND_ORDNER>` | Vorstandsordner in Nextcloud aus Sicht des Bot-Users, ohne Leerzeichen |
| `<NC_PROTOKOLL_VORLAGE>` | Pfad zur Protokoll-Vorlage mit Dateiendung, ohne Leerzeichen |
| `<LLM_API_URL>` | Optional: OpenAI-kompatibler Endpunkt, volle URL bis /chat/completions |
| `<LLM_MODELL>` | Optional: Modellname zu diesem Endpunkt |
| `<DATENSCHUTZ_URL>` | Link auf eure Datenschutzhinweise |
| `<CORS_ALLOWLIST>` | Adressen eurer Websites mit https://, durch Komma getrennt |
| `<VO_INTERESSENTEN_GRUPPE_ID>` | Nummer eurer VO-Gruppe für Interessierte von der Website |
| `<VO_NEWSLETTER_GRUPPE_ID>` | Nummer eurer VO-Newsletter-Gruppe |
| `<KONTAKT_EMAIL>` | Funktionsadresse des Vorstands |
| `<DIGITAL_EMAIL>` | Funktionsadresse eures Digital-Ressorts |
| `<STADT>` | Stadt oder Region für die Presse-Stichwörter |

## Website, Formulare und Kontakte

### Event-Anmeldung von der Website

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/01-event-anmeldung-website.json](flows/bestand/01-event-anmeldung-website.json)

Anmeldungen aus eurem Website-Formular landen direkt in VereinOnline. Passt die E-Mail-Adresse zu einem Mitglied, wird dessen Datensatz angemeldet, sonst wird ein Gast angelegt.

> Umlaute in Gastnamen können doppelt kodiert ankommen. Die Lösung steht in Kapitel 04, Abschnitt 3.4.

**Das braucht ihr**

- Credentials: `VO Header Auth (Write-User)`
- Platzhalter: `<CORS_ALLOWLIST>` `<VO_API_URL>`

**Aktivieren**

1. Write-Service-User in VO nur mit den Rechten Mitglieder lesen und anmelden anlegen (Kapitel 04).
2. Einmal mit falschem Token testen, damit ihr den stillen Anonym-Fallback der VO-API kennt.
3. Die Vorlage prüft nicht, ob die anmeldende Person die Adresse wirklich besitzt. Ergänzt das oder entscheidet bewusst dagegen.
4. Website-Formular auf `https://<FLOW_SUBDOMAIN>.<BASIS_DOMAIN>/webhook/event-anmeldung` zeigen lassen.
5. Einmal als Mitglied und einmal als Gast testen, Ergebnis in VO prüfen.

### Erstkontakt: Mitglied werden

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/02-erstkontakt-mitglied-werden-website.json](flows/bestand/02-erstkontakt-mitglied-werden-website.json)

Das Formular Mitglied werden schreibt Interessierte in eine VO-Gruppe. VereinOnline verschickt die Bestätigungsmail (Double-Opt-In), euer Digital-Ressort bekommt eine kurze Mail.

**Das braucht ihr**

- Credentials: `Flow SMTP`, `VO Header Auth (Write-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CORS_ALLOWLIST>` `<DIGITAL_EMAIL>` `<KREIS_NAME>` `<SMTP_FROM>` `<VO_API_URL>` `<VO_INTERESSENTEN_GRUPPE_ID>`

**Aktivieren**

1. Interessenten-Gruppe in VO anlegen und Nummer notieren.
2. Mit der eigenen Adresse testen, ob die Bestätigungsmail kommt.
3. SMTP-Versand testen.

### Newsletter-Anmeldung

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/07-newsletter-anmeldung-website.json](flows/bestand/07-newsletter-anmeldung-website.json)

Die Newsletter-Anmeldung auf der Website trägt die Adresse in eure VO-Newsletter-Gruppe ein. Die Bestätigung übernimmt VereinOnline.

**Das braucht ihr**

- Credentials: `VO Header Auth (Write-User)`
- Platzhalter: `<CORS_ALLOWLIST>` `<VO_API_URL>` `<VO_NEWSLETTER_GRUPPE_ID>`

**Aktivieren**

1. Newsletter-Gruppe in VO anlegen und Nummer notieren.
2. Double-Opt-In mit der eigenen Adresse testen.

### Kontaktformular

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/08-kontaktformular-website.json](flows/bestand/08-kontaktformular-website.json)

Nimmt Nachrichten vom Website-Formular an, prüft Pflichtfelder, Datenschutz-Häkchen und ein verstecktes Spam-Feld und mailt sie an den Vorstand. Läuft ohne VereinOnline.

**Das braucht ihr**

- Credentials: `Flow SMTP`
- Platzhalter: `<BASIS_DOMAIN>` `<CORS_ALLOWLIST>` `<DIGITAL_EMAIL>` `<KONTAKT_EMAIL>` `<KREIS_NAME>` `<SMTP_FROM>`

**Aktivieren**

1. Prüfen, ob SPF und DKIM eures Mail-Anbieters den Versand abdecken.
2. Testmail abschicken und den Spam-Ordner ansehen.

### Kontakt-Formular für Messen und Auftritte

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/02-lead-formular-events.json](flows/templates/02-lead-formular-events.json)

Ein Formular für Stände und Veranstaltungen. Pro Anlass erzeugt ihr einen QR-Code mit dem Zusatz `?quelle=<anlass>`. Jeder Kontakt kommt als Mail ans Team und als Zeile in eine n8n-Data-Table.

> Nachbau nach Beschreibung. Der Workflow, der auf der Referenz läuft, ließ sich nicht exportieren.

**Das braucht ihr**

- Credentials: `Flow SMTP`
- Platzhalter: `<DATENSCHUTZ_URL>` `<DIGITAL_EMAIL>` `<KREIS_NAME>` `<SMTP_FROM>`
- n8n mit Data Tables

**Aktivieren**

1. In n8n die Data Table wj-leads anlegen, alle Spalten vom Typ String: erfasst_am, quelle, name, unternehmen, email, telefon, interesse, nachricht.
2. Formulartext, Auswahlliste bei Interesse und Datenschutz-Link anpassen.
3. Workflow aktivieren und die Production-URL des Formulars aus dem Trigger-Node kopieren.
4. Im Browser mit ?quelle=test absenden, Mail und Tabellenzeile prüfen. Ein Test mit curl schlägt fehl, weil Bots abgewiesen werden.
5. Pro Anlass einen QR-Code auf die URL mit passendem quelle-Wert erzeugen.
6. Festlegen, wann Einträge aus der Data Table und aus dem Postfach gelöscht werden.

## Events und Stammtisch

### Neues Event im Talk ankündigen

**Status:** Referenz-erprobt. **Datei:** [flows/templates/01-talk-event-ankuendigung.json](flows/templates/01-talk-event-ankuendigung.json)

Jedes neu angelegte VO-Event wird einmal im Talk-Raum angekündigt, mit Datum, Ort, Anmeldelink und fertigem WhatsApp-Link zum Weiterreichen.

> Getestet am 17.08.2026 auf der Referenz-Instanz.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja

**Aktivieren**

1. Bot-User in den Ziel-Raum einladen.
2. Titel-Ausschlussliste an eure Eventnamen anpassen.
3. Aktivieren. Der erste Lauf merkt sich nur den Bestand und sendet nichts.

### Event-Erinnerung 7 Tage und 24 Stunden vorher

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/03-event-reminder-7d-24h.json](flows/bestand/03-event-reminder-7d-24h.json)

Erinnert im Talk an Events mit mindestens einer Anmeldung, mit WhatsApp-Link zum Weiterreichen. Stammtische, abgesagte Events und Vorstandssitzungen bleiben außen vor.

> Gegenüber der Referenz wurde in der Vorlage das Lesen der Uhrzeit robuster gemacht (VO liefert teils nur die Stunde).

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja

**Aktivieren**

1. Talk-Raum anlegen und Bot-User einladen.
2. Titel-Ausschlussliste anpassen.
3. Einmal manuell ausführen, dann aktivieren.

### Stammtisch-Anmeldestand

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/03-stammtisch-anmeldestand.json](flows/templates/03-stammtisch-anmeldestand.json)

Meldet für jedes VO-Event mit Stammtisch im Titel dreimal den Anmeldestand: am Vorabend, kurz vor und zum Anmeldeschluss. Dazu ein WhatsApp-Text zum Antippen. Den Text kann optional eine KI schreiben. Ohne KI, bei Fehlern oder bei unbrauchbarer Antwort gilt ein fester Text.

> Ausgangspunkt ist ein Entwurf der Referenz-Instanz. Die Fassung hier wurde umgebaut und ist so noch nicht gelaufen. Reasoning-Modelle können die Parameter max_tokens und temperature ablehnen oder alle Tokens zum Nachdenken verbrauchen; dann erscheint der feste Text.

**Das braucht ihr**

- Credentials: `LLM API (Bearer)`, `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<KREIS_NAME>` `<LLM_API_URL>` `<LLM_MODELL>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja
- Optional ein OpenAI-kompatibler KI-Anbieter

**Aktivieren**

1. Im Node Stammtisch-Fenster prüfen die CONFIG ansehen: Vorabend-Uhrzeit, Anmeldeschluss, optional eigene Räume und Rufnummern der Lokale.
2. Zeitzone der n8n-Instanz auf Europe/Berlin stellen.
3. Nur mit KI: Endpunkt und Modell eintragen und das Credential LLM API (Bearer) zuweisen. An den Anbieter gehen Titel, Uhrzeiten, Wochentag, Ort bzw. Lokalname und die Anfänge früherer Texte.
4. Ohne KI: Platzhalter stehen lassen oder leeren. Meldet n8n beim Aktivieren ein fehlendes Credential, den Node KI-Text schreiben deaktivieren.
5. Bot-User in den Raum einladen, mit einem Test-Stammtisch in VO alle drei Zeitpunkte durchspielen.

### Foto-Ordner auf Zuruf

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/05-foto-drop-manuell.json](flows/bestand/05-foto-drop-manuell.json)

Über ein kleines Formular entsteht ein Upload-Ordner in Nextcloud. Gäste können hochladen, aber nichts ansehen. Der Link kommt mit WhatsApp-Vorlage in den Talk.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<KREIS_NAME>` `<NC_BOT_USER>` `<TALK_ZIEL_TOKEN>`
- Ordner 09_Fotos mit Schreibrecht für den Bot-User

**Aktivieren**

1. Ordner 09_Fotos für den Bot-User anlegen.
2. Hinweistext der Freigabe anpassen.
3. Aktivieren und die Formular-URL an die Foto-Verantwortlichen geben.

### Foto-Ordner automatisch nach dem Event

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/06-foto-drop-nach-event.json](flows/bestand/06-foto-drop-nach-event.json)

Wie der Foto-Ordner auf Zuruf, nur automatisch: bei eintägigen Events 2 Stunden nach Beginn, bei mehrtägigen 30 Minuten vorher.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<KREIS_NAME>` `<NC_BOT_USER>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja
- Ordner 09_Fotos mit Schreibrecht für den Bot-User

**Aktivieren**

1. Zuerst die Variante auf Zuruf zum Laufen bringen.
2. Titel-Ausschlussliste anpassen.
3. Mit einem Test-Event in VO prüfen.

### Feedback nach Events, anonym

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/08-feedback-nach-event.json](flows/templates/08-feedback-nach-event.json)

Rund 24 Stunden nach einem Event bekommt das Orga-Team einen Formular-Link zum Weiterreichen. Die Antworten landen ohne Namen in einer Data Table. Montags geht eine Zusammenfassung an den Vorstand.

> Der Workflow speichert keinen Namen und keine IP-Adresse und legt keine Ausführungsprotokolle ab, deshalb seht ihr auch Fehler nicht in der Ausführungsliste. Jede Zeile der Tabelle hat einen Zeitstempel, und euer Webserver führt unabhängig davon Zugriffsprotokolle. Da VO keine verlässliche Endzeit liefert, wird ab Beginn des letzten Veranstaltungstags gerechnet.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<FLOW_SUBDOMAIN>` `<KREIS_NAME>` `<TALK_VORSTAND_TOKEN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja
- n8n mit Data Tables
- Talk-Raum für das Orga-Team und Raum für den Vorstand

**Aktivieren**

1. In n8n die Data Table wj-feedback anlegen, alle Spalten vom Typ String: event, bewertung, gut, aendern.
2. Titel-Ausschlussliste im Node Fällige Events anpassen.
3. Aktivieren und prüfen, ob die Production-URL des Formulars auf /form/wj-feedback endet.
4. Im Browser eine Testantwort mit ?event=test abschicken, Tabelle prüfen, den Montags-Strang einmal manuell ausführen.
5. Testzeile wieder löschen.

### Marketing-Entwürfe zu neuen Events

**Status:** Scaffold. **Datei:** [flows/bestand/12-event-marketing-generator-scaffold.json](flows/bestand/12-event-marketing-generator-scaffold.json)

Gerüst: erkennt neue Events und meldet sie im Talk. Die Texterzeugung ist noch nicht gebaut.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja

**Aktivieren**

1. KI-Anbieter und Tonalität festlegen.
2. TODOs im Code-Node ausbauen, erst dann aktivieren.

## Mitglieder

### Montags: Geburtstage und Jubiläen

**Status:** Referenz-erprobt. **Datei:** [flows/bestand/04-montagsdigest-geburtstage-jubilaeen.json](flows/bestand/04-montagsdigest-geburtstage-jubilaeen.json)

Jeden Montag eine Talk-Nachricht mit den Geburtstagen und Mitgliedsjubiläen der nächsten 7 Tage. Gibt es keine, wird nichts gesendet.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle

**Aktivieren**

1. Ziel-Raum bewusst intern wählen, es geht um personenbezogene Daten.
2. Prüfen, ob die Mitgliederzahl aus der API zur VO-Oberfläche passt.

### Datenpflege-Erinnerung

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/04-datenpflege-reminder.json](flows/templates/04-datenpflege-reminder.json)

Am 1. März und 1. September bekommt der Vorstand eine Liste, bei wem Geburtstag, Aufnahmedatum oder E-Mail-Adresse fehlen oder offensichtlich falsch sind, nach Feld sortiert. Mitglieder werden nicht angeschrieben.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_VORSTAND_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle
- Lese-User darf die Felder geburtstag, aufnahmemitglied, g_email und p_email sehen

**Aktivieren**

1. Pflichtfelder in der Liste PFLICHT im Node Lücken suchen festlegen.
2. Vorstands-Raum anlegen und Bot-User einladen.
3. Einmal manuell ausführen und die Liste stichprobenartig mit VO vergleichen. Achtet darauf, ob nur Mitglieder erscheinen: Die Vorlage filtert auf die Rolle Mitglied.

### Wer wird dieses Jahr 40?

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/06-alumni-vorschau.json](flows/templates/06-alumni-vorschau.json)

Am 1. jedes Monats ein Bericht an den Vorstand: welche Mitglieder im laufenden Jahr 40 werden, mit kurzer Checkliste zur Verabschiedung. Es wird nichts geändert. Ohne Treffer kommt keine Nachricht.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_VORSTAND_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle
- Lese-User darf das Feld geburtstag sehen

**Aktivieren**

1. Rollenname Mitglied im Node VO GetMembers an eure VO anpassen.
2. Vorstands-Raum anlegen und Bot-User einladen.
3. Einmal manuell ausführen und die Namen mit VO vergleichen.

### Neue Interessierte begrüßen

**Status:** Scaffold. **Datei:** [flows/bestand/10-neumitglieder-welcome-scaffold.json](flows/bestand/10-neumitglieder-welcome-scaffold.json)

Gerüst: meldet neue Interessierte aus VO im Talk. Die mehrstufige Begrüßung ist noch nicht gebaut.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle

**Aktivieren**

1. Texte vom Vorstand abnehmen lassen.
2. TODOs im Code-Node ausbauen.

### VereinOnline zu Nextcloud abgleichen

**Status:** Scaffold. **Datei:** [flows/bestand/09-vo-nc-sync-scaffold.json](flows/bestand/09-vo-nc-sync-scaffold.json)

Gerüst für den Abgleich: meldet neue aktive Mitglieder im Talk. Konten werden noch nicht automatisch angelegt.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle
- Für den Ausbau ein eigenes Nextcloud-Admin-Credential

**Aktivieren**

1. Vorstandsbeschluss für automatische Konten einholen.
2. Wochenlang nur berichten lassen, bevor etwas geschrieben wird.
3. Das Deaktivieren von Konten nur mit Bestätigung durch einen Menschen bauen.

### Aktivierungs-Score

**Status:** Scaffold. **Datei:** [flows/bestand/11-aktivierungs-score-scaffold.json](flows/bestand/11-aktivierungs-score-scaffold.json)

Gerüst: schickt quartalsweise die Zahl der Mitglieder. Die eigentliche Bewertung ist noch nicht gebaut.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<TALK_ZIEL_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle

**Aktivieren**

1. Mit dem Vorstand festlegen, was gemessen werden soll.
2. TODOs im Code-Node ausbauen.

## Vorstand und Öffentlichkeit

### Sitzungsordner und Protokoll-Vorlage

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/07-sitzungsordner-protokoll.json](flows/templates/07-sitzungsordner-protokoll.json)

24 Stunden vor einer Sitzung entsteht ein Ordner mit Datum und Titel, die Protokoll-Vorlage wird hineinkopiert und der Link zum Dokument geht in den Talk. Vorhandene Dateien werden nicht überschrieben.

> Die Erinnerung an fehlende Protokolle nach der Sitzung ist nicht enthalten. Die WebDAV-Befehle MKCOL, COPY und PROPFIND sind gegen eine echte Nextcloud noch nicht erprobt.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<NC_BOT_USER>` `<NC_PROTOKOLL_VORLAGE>` `<NC_VORSTAND_ORDNER>` `<TALK_VORSTAND_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.events.alledaten=ja
- Nextcloud Office (Collabora), wenn der Link direkt zum Bearbeiten führen soll

**Aktivieren**

1. In Nextcloud den Ordner `<NC_VORSTAND_ORDNER>/Sitzungen` und die Vorlage `<NC_PROTOKOLL_VORLAGE>` anlegen.
2. Bot-User Schreibrecht auf den Vorstandsordner geben.
3. Im Node Sitzungen erkennen die Liste GREMIEN prüfen. Das Muster trifft Titel mit sitzung, vorstand oder AK. Sollen Arbeitskreise eigene Ordner und Räume bekommen, ergänzt Einträge davor.
4. Mit einem Test-Event in VO prüfen, das in weniger als 24 Stunden beginnt.

### Kennzahlen zur Mitgliederentwicklung

**Status:** Schema-validiert (ungetestet). **Datei:** [flows/templates/05-kennzahlen-snapshot.json](flows/templates/05-kennzahlen-snapshot.json)

Am 1. des Monats: Zahl der Mitglieder und Interessierten, Ein- und Austritte, Altersgruppen. Kurzbericht an den Vorstand und eine Zeile in einer CSV-Datei im Vorstandsordner. Die Datei enthält nur Zahlen.

> Fehlen plötzlich mehr als 30 Prozent der Mitglieder oder lässt sich die CSV nicht lesen, bricht der Lauf ab und schreibt nichts.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`, `VO Header Auth (Lese-User)`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<NC_BOT_USER>` `<NC_VORSTAND_ORDNER>` `<TALK_VORSTAND_TOKEN>` `<VO_API_URL>`
- In der VO-Basiskonfiguration: api.getmembers=alle
- Lese-User darf das Feld geburtstag sehen

**Aktivieren**

1. Vorstandsordner anlegen, Bot-User Schreibrecht geben.
2. Rollennamen Mitglied und Interessent in den beiden VO-Nodes an eure VO anpassen.
3. Aktivieren. Ein- und Austritte erscheinen ab dem zweiten Monat, weil n8n den Vergleichsstand nur bei aktivem Workflow speichert.
4. Die Zahlen des ersten Laufs mit der VO-Oberfläche vergleichen.

### Presse-Beobachtung

**Status:** Scaffold. **Datei:** [flows/bestand/13-presse-monitor-rss-scaffold.json](flows/bestand/13-presse-monitor-rss-scaffold.json)

Gerüst: liest einen Google-Alerts-Feed und meldet Treffer im Talk. Ohne eingetragene Feed-Adresse passiert nichts.

**Das braucht ihr**

- Credentials: `Nextcloud Bot-User`
- Platzhalter: `<BASIS_DOMAIN>` `<CLOUD_SUBDOMAIN>` `<STADT>` `<TALK_ZIEL_TOKEN>`

**Aktivieren**

1. Google Alert anlegen und die RSS-Adresse im Node eintragen.
2. Stichwörter anpassen.
