# flows/ - Importierbare n8n-Templates des WJ-Kreis-Digital-Standards

Stand: 2026-12-08. Alle Flows mit Beschreibung, Status, Aktivierungsschritten und JSON stehen auf der Seite [flows.html](../flows.html) bzw. [flows.md](../flows.md). Die Templates sind kreis-neutrale Exporte oder Neubauten, importierbar ueber n8n "Workflow importieren aus Datei". Sie enthalten keine echten Instanz-Werte: Domains, Tokens, Gruppen-IDs und Credential-IDs sind durch Platzhalter in spitzen Klammern ersetzt (Konvention: `scripts/kreis.conf.example`, Schema: `meta/variablen-schema.md`).

## Was hier liegt

- **`bestand/`**: 13 Workflows der Referenz-Installation (8 aktive Flows plus 5 inaktive Scaffolds), sanitisiert exportiert. Vollstaendiges Manifest mit Platzhalter-Verzeichnis, Detailbeschreibung und Aktivierungs-Checklisten je Flow: `../meta/flows-bestand-manifest.md`.
- **`templates/`**: Fuer den Standard gebaute oder nachgebaute Flows. Acht Templates; 02 bis 08 sind ungetestet. Doku je Flow: [flows.md](../flows.md).

## Status-Kennzeichnung

| Status | Bedeutung |
|---|---|
| **Referenz-erprobt** | Laeuft produktiv auf der Referenz-Installation; das Template ist der sanitisierte Export dieses Stands |
| **Scaffold** | Auf der Referenz als inaktives Geruest angelegt; Ausbaurichtung als TODO im Code-Node dokumentiert, erst nach Ausbau aktivieren |
| **Schema-validiert (ungetestet)** | Mit dem n8n Workflow SDK gebaut und fehlerfrei validiert, aber noch ohne End-to-End-Livetest; vor produktivem Einsatz einmal manuell durchspielen |

## Der Import-Weg (fuer jeden Flow gleich)

1. **Credentials anlegen** nach Kapitel 04 (Rechte-Minimalprinzip). Die Templates referenzieren Credentials nur ueber sprechende Namen ohne IDs; legt sie VOR dem Import unter exakt diesen Namen an, dann verbindet n8n sie beim Import automatisch: `VO Header Auth (Lese-User)`, `VO Header Auth (Write-User)`, `Nextcloud Bot-User`, `Flow SMTP`, optional `LLM API (Bearer)` (Header Auth, Header `Authorization`, Wert `Bearer <Schluessel>`) (Details und Minimal-Rechte: Manifest, Abschnitt Credentials).
2. **Platzhalter ersetzen** (Suchen und Ersetzen ueber die JSON-Dateien) mit den Werten aus eurer `kreis.conf`, z. B. `<BASIS_DOMAIN>`, `<CLOUD_SUBDOMAIN>`, `<VO_API_URL>`, dazu Flow-Detailwerte wie `<TALK_ZIEL_TOKEN>` oder VO-Gruppen-IDs. Vollstaendige Tabelle: Manifest, Abschnitt Platzhalter-Verzeichnis.
3. **Importieren**: n8n-UI, "Workflow importieren aus Datei", JSON auswaehlen. Webhook- und Form-URLs entstehen beim Import neu (die Original-UUIDs der Referenz sind entfernt).
4. **Credential-Gotcha pruefen**: Nach einem JSON-Import haengen Credential-Referenzen manchmal im Zustand "Referenz da, Auth None". Der Node zeigt einen gruenen Haken, liefert aber 401. In dem Fall am betroffenen Node das Credential einmal loeschen und neu zuweisen.
5. **Aktivierungs-Checkliste des Flows abarbeiten** (im Manifest bzw. in der Template-Doku), Testlauf manuell ausfuehren, erst dann aktivieren.

Empfohlene Reihenfolge fuer einen neuen Kreis: Tag-1-Flows 05 und 08 (brauchen kein VereinOnline), nach der VO-Anbindung aus Kapitel 04 dann 03, 04, 06 und die Website-Write-Flows 01, 02, 07. Scaffolds nur importieren, wenn ihr sie ausbauen wollt.

## Platzhalter-Verzeichnis (alle Platzhalter der JSONs)

Quelle "kreis.conf" heisst: exakt der gleichnamige Wert aus eurer `kreis.conf`. Quelle "Flow-Detailwert" heisst: den Wert beschafft ihr euch beim Einrichten des jeweiligen Flows (Fundort in der Beschreibung). Details, Beispiele und Zuordnung je Flow: `../meta/flows-bestand-manifest.md`, Abschnitt Platzhalter-Verzeichnis.

Seit 2026-08-17 haben auch alle Flow-Detailwerte einen festen Platz im zentralen Contract: Block 7 "Automatisierungen (Flow)" in `../scripts/kreis.conf.example` bzw. im Konfigurator (`../konfigurator.html`). Ihr koennt damit saemtliche Platzhalter dieser Tabelle zentral ueber eure `kreis.conf` setzen und per Suchen-und-Ersetzen in die JSONs uebernehmen.

| Platzhalter | Quelle | Bedeutung |
|---|---|---|
| `<BASIS_DOMAIN>` | kreis.conf | Basis-Domain eures Kreises, z. B. `wj-musterstadt.de` |
| `<CLOUD_SUBDOMAIN>` | kreis.conf | Subdomain-Label der Nextcloud (Default `cloud`) |
| `<KREIS_NAME>` | kreis.conf | Voller Kreisname, taucht in Mail- und Talk-Texten auf |
| `<SMTP_FROM>` | kreis.conf | Absenderadresse fuer Flow-Mails |
| `<VO_API_URL>` | Flow-Detailwert | Prod-URL eurer VereinOnline-Instanz inkl. Protokoll und Slash am Ende (Kapitel 04 Abschnitt 1.2) |
| `<NC_BOT_USER>` | Flow-Detailwert | Nextcloud-Username eures Bot-Users (Kapitel 03/05) |
| `<TALK_ZIEL_TOKEN>` | Flow-Detailwert | Raum-Token des Talk-Ziel-Raums, aus der Raum-URL `/call/<token>`; der Bot-User muss Raum-Mitglied sein |
| `<CORS_ALLOWLIST>` | Flow-Detailwert | Kommagetrennte Origin-Liste eurer Website-Domains inkl. Protokoll |
| `<VO_INTERESSENTEN_GRUPPE_ID>` | Flow-Detailwert | Numerische VO-Gruppen-ID eurer Website-Interessenten-Gruppe (VO-Gruppenverwaltung) |
| `<VO_NEWSLETTER_GRUPPE_ID>` | Flow-Detailwert | Numerische VO-Gruppen-ID eurer Newsletter-Gruppe |
| `<KONTAKT_EMAIL>` | Flow-Detailwert | Funktionsadresse eures Vorstands fuer Kontaktanfragen |
| `<DIGITAL_EMAIL>` | Flow-Detailwert | Funktionsadresse eures Digital-Ressorts |
| `<STADT>` | Flow-Detailwert | Stadt/Region fuer die Presse-Keywords (nur Flow 13, im Regex) |
| `<FLOW_SUBDOMAIN>` | kreis.conf | Subdomain-Label eurer n8n-Instanz (Default `flow`), fuer Formular-Links |
| `<TALK_VORSTAND_TOKEN>` | Flow-Detailwert | Raum-Token eines Talk-Raums nur fuer den Vorstand |
| `<NC_VORSTAND_ORDNER>` | Flow-Detailwert | Vorstandsordner relativ zum Datei-Stamm des Bot-Users, ohne Leerzeichen |
| `<NC_PROTOKOLL_VORLAGE>` | Flow-Detailwert | Pfad zur Protokoll-Vorlage inkl. Dateiendung, ohne Leerzeichen |
| `<LLM_API_URL>` | Flow-Detailwert, optional | OpenAI-kompatibler Endpunkt bis `/chat/completions`; leer = fester Text |
| `<LLM_MODELL>` | Flow-Detailwert, optional | Modellname zum Endpunkt |
| `<DATENSCHUTZ_URL>` | Flow-Detailwert | Link auf eure Datenschutzhinweise |

## Uebersicht bestand/

| Nr | Datei | Flow | Status |
|---|---|---|---|
| 01 | `bestand/01-event-anmeldung-website.json` | Event-Anmeldung Website zu VO | Referenz-erprobt |
| 02 | `bestand/02-erstkontakt-mitglied-werden-website.json` | Erstkontakt Mitglied werden (Website) | Referenz-erprobt |
| 03 | `bestand/03-event-reminder-7d-24h.json` | Event-Reminder 7d und 24h vorher | Referenz-erprobt (zeit-Parser im Template abgesichert, siehe Manifest) |
| 04 | `bestand/04-montagsdigest-geburtstage-jubilaeen.json` | Montagsdigest Geburtstage und Jubilaeen | Referenz-erprobt |
| 05 | `bestand/05-foto-drop-manuell.json` | Foto-Drop auf Zuruf (n8n-Formular) | Referenz-erprobt |
| 06 | `bestand/06-foto-drop-nach-event.json` | Foto-Drop automatisch 2h nach Event | Referenz-erprobt |
| 07 | `bestand/07-newsletter-anmeldung-website.json` | Newsletter-Anmeldung (Website) | Referenz-erprobt |
| 08 | `bestand/08-kontaktformular-website.json` | Kontaktformular als Mail-Relay | Referenz-erprobt |
| 09 | `bestand/09-vo-nc-sync-scaffold.json` | VereinOnline zu Nextcloud Sync (Kern-Flow) | Scaffold |
| 10 | `bestand/10-neumitglieder-welcome-scaffold.json` | Neumitglieder-Welcome | Scaffold |
| 11 | `bestand/11-aktivierungs-score-scaffold.json` | Aktivierungs-Score (quartalsweise) | Scaffold |
| 12 | `bestand/12-event-marketing-generator-scaffold.json` | Event-Marketing-Generator | Scaffold |
| 13 | `bestand/13-presse-monitor-rss-scaffold.json` | Presse-Monitor (Google Alerts RSS) | Scaffold |

Details je Flow (Zweck, Trigger, Credentials, Platzhalter, Aktivierungs-Checkliste): `../meta/flows-bestand-manifest.md`. Dort steht auch, welche 2 Referenz-Workflows nicht exportierbar waren (das Lead-Formular ist inzwischen als Template 02 nachgebaut).

## Uebersicht templates/

| Nr | Datei | Flow | Status |
|---|---|---|---|
| 01 | `templates/01-talk-event-ankuendigung.json` | Talk-Event-Ankuendigung bei neuem VO-Event (Katalog-Flow 8) | Referenz-erprobt (E2E-Test 2026-08-17: Seeding, Diff-Erkennung und Talk-Post mit echten Credentials verifiziert) |
| 02 | `templates/02-lead-formular-events.json` | Lead-Formular fuer Event-Auftritte (Katalog 10) | Schema-validiert (ungetestet) |
| 03 | `templates/03-stammtisch-anmeldestand.json` | Stammtisch-Anmeldestand | Schema-validiert (ungetestet) |
| 04 | `templates/04-datenpflege-reminder.json` | Datenpflege-Reminder (Katalog 11) | Schema-validiert (ungetestet) |
| 05 | `templates/05-kennzahlen-snapshot.json` | Kennzahlen-Snapshot Mitglieder (Katalog 14) | Schema-validiert (ungetestet) |
| 06 | `templates/06-alumni-vorschau.json` | Alumni-Vorschau Altersgrenze 40 (Katalog 15, nur Bericht) | Schema-validiert (ungetestet) |
| 07 | `templates/07-sitzungsordner-protokoll.json` | Sitzungsordner und Protokoll-Vorlage (Katalog 13) | Schema-validiert (ungetestet) |
| 08 | `templates/08-feedback-nach-event.json` | Feedback-Bogen nach Event, anonym (Katalog 16) | Schema-validiert (ungetestet) |

Beschreibung, Voraussetzungen und Aktivierungsschritte je Flow: [flows.md](../flows.md). Nach Aenderungen an einer JSON-Datei die Seite neu erzeugen: `python3 scripts/build-flows-seite.py`.
