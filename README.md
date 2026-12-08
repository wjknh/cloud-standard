# WJ-Kreis-Digital-Standard

> **Web-Fassung zum Durchklicken: https://cloud-standard.wjknh.de** · Dieses Repo ist die kanonische Quelle (CC BY-SA 4.0).

> Stand: 2026-08-17. Referenz-Installation: WJ Konstanz-Hegau (Server "hafen", hafen.wj-konstanz-hegau.de). Faktenbasis: Bestandsaufnahme vom 2026-08-13, Inventare in `meta/`.

## Was dieses Paket ist

Dieses Paket dokumentiert die digitale Welt eines WJ-Kreises als replizierbaren Standard: eine selbst gehostete Nextcloud als Arbeitsraum (Dateien, Identity, Talk), VereinOnline als System of Record für Mitglieder und Events, und n8n ("Flow") als Kurier dazwischen. Es ist keine Konzeptstudie. Alles hier Beschriebene läuft produktiv bei WJ Konstanz-Hegau und wurde einmal komplett repliziert, als Demo-Instanz für WJ Hochrhein. Jede Zahl, jeder Port und jede Konfiguration in den Kapiteln stammt aus der Bestandsaufnahme dieser Referenz-Installation, nicht aus Herstellerdokumentation.

Das Ziel: Jeder deutsche WJ-Kreis soll dieses System nachbauen können, ohne die Fehler noch einmal zu machen, die die Referenz bereits erlitten und gelöst hat. Der Standard ist dafür gebaut, dass er eine Amtsübergabe überlebt. Ehrenamt heißt: keine Vollzeit-IT, wenig Handarbeit, viel Automatik.

## Für wen

Zwei Zielgruppen, zwei Lesetiefen:

**Kreissprecherinnen und Kreissprecher** (und der übrige Vorstand) brauchen das Zielbild und den Weg dorthin, keine occ-Kommandos. Lest Kapitel 01 (Architektur-Überblick) und Kapitel 07 (Rollout-Runbook). Kapitel 01 erklärt, was zur digitalen Welt eines Kreises gehört und nach welcher Regel Daten wo liegen. Kapitel 07 zeigt, wie euer Kreis ohne Vorab-Investition per Demo startet und später auf einen eigenen Server umzieht. Zusammen sind das die Grundlage für einen Vorstandsbeschluss.

**Technik-Verantwortliche** (Digitalressort, Stabsstelle Digitales, der Mensch mit SSH-Zugang) lesen alles, in der Reihenfolge 08, dann 01 bis 07. Kapitel 08 (Server-Grundprovisionierung) gehört chronologisch vor Kapitel 02 und steht nur wegen der stabilen Kapitelnummern am Ende; wer bei null startet, beginnt dort. Danach bauen die Kapitel aufeinander auf: erst das Zielbild, dann die Basis, dann die Schichten darüber, zuletzt Betrieb und Rollout. Kreise ohne VereinOnline lesen zusätzlich Kapitel 09.

## Kapitel-Übersicht

| Kapitel | Inhalt in einem Satz |
|---|---|
| [01 Architektur-Überblick](01-architektur-ueberblick.md) | Das Drei-Schichten-Zielbild (öffentlich, Mitglieder-Arbeitsraum, unsichtbare Infrastruktur) und die Architektur-Regel, wo welche Daten liegen. |
| [02 Nextcloud-Basis](02-nextcloud-basis.md) | Aufsetzen und Strukturieren der Kreis-Nextcloud: Server-Anforderungen, zwei belegte Installationswege, App-Auswahl, Gruppen und die Gruppenordner-Rechte-Matrix. |
| [03 Office, Talk und HPB](03-office-talk-hpb.md) | Die Echtzeit-Schicht: Collabora als Office im Browser, Talk als WhatsApp-Ersatz und das High-Performance-Backend, das Videokonferenzen stabil macht. |
| [04 VereinOnline-Anbindung](04-vereinonline-anbindung.md) | Die VO-API als Fundament der Automatisierung: Grundlagen, Service-User mit minimalen Rechten und sämtliche Fallen, die die Referenz selbst erlitten hat. |
| [05 Automatisierungen ("Flow")](05-automatisierungen.md) | Der Flow-Katalog in drei Ausbaustufen, die Baupläne der aktiven Referenz-Workflows und die Betriebs-Basics der n8n-Instanz. |
| [06 Betrieb und Sicherheit](06-betrieb-und-sicherheit.md) | Wie das System läuft, wenn niemand hinschaut: automatische Updates mit Self-Heal, Backup-Konzept, Secrets-Handling und schlankes Monitoring. |
| [07 Rollout-Runbook](07-rollout-runbook.md) | Das Demo-first-Pattern: Ein Paten-Kreis hostet eine vollwertige Demo für den Interessenten-Kreis, die später per Kopiervorgang auf einen eigenen Server umzieht. |
| [08 Server-Grundprovisionierung](08-server-grundprovisionierung.md) | Der komplette Weg von "Server bestellt" bis "bereit für Kapitel 02": Domain- und Mail-Vorarbeit, `kreis.conf`, Ubuntu 26.04, Grundhärtung und Basisdienste, scriptbar und lockout-sicher. |
| [09 Variante ohne VereinOnline](09-variante-ohne-vereinonline.md) | Die V2-Architektur für Kreise ohne VO(-API): Nextcloud als System of Record mit Kontakte-App, Kreis-Kalender und Formularen, inklusive Mapping aller 20 Flows und Migrationspfad zurück zu V1. |

**Alle n8n-Flows zum Herunterladen:** [Flow-Vorlagen](flows.md) ([Web-Fassung](https://cloud-standard.wjknh.de/flows.html)), je Flow mit Beschreibung, Status, Aktivierungsschritten und JSON.

Kapitel 04 hat dabei den größten kreisübergreifenden Sofortwert: VereinOnline hat jeder Kreis, die dokumentierten API-Erkenntnisse gelten also auch ohne eigene Nextcloud oder n8n-Instanz.

## Was im Ordner `meta/` liegt

Die Inventare (`inventory-*.md`), die Flow-Kataloge und die QA-Protokolle (`qa-*.md`) sind die Faktenbasis und das Prüfprotokoll der Kapitel. Sie sind interne Arbeitsunterlagen des Digitalressorts und deshalb im veröffentlichten Repo (github.com/wjknh/cloud-standard) bewusst nicht enthalten; wo Kapitel auf meta/-Dateien verweisen, ist die interne Faktenbasis der Referenz gemeint. Zum veröffentlichten Paket gehören die Kapitel, der Konfigurator, scripts/ und flows/.

Zwei ausführbare Beigaben gehören dagegen zum publizierbaren Paket: Der **Konfigurator** (`konfigurator.html`, lokal im Browser zu öffnen) erzeugt aus einem Formular die `kreis.conf` mit allen kreisspezifischen Werten; er überträgt keine Daten und fragt keine Secrets ab. Und der Ordner **`scripts/`** enthält die Provisionierungs-Scripts (`01-provision-server.sh` bis `05-backup.sh`) samt `kreis.conf.example` und `README-scripts.md` mit Rollback-Hinweisen; Kapitel 08 beschreibt, wann welches Script läuft.

## Grundsätze aller Kapitel

Der Standard nennt Secrets nur als Key-Namen oder Platzhalter, nie als Werte. Er enthält keine personenbezogenen Mitgliederdaten; Funktionen werden rollenbasiert beschrieben. Offene Punkte und Lücken der Referenz-Installation stehen ehrlich in den Kapiteln, statt wegdokumentiert zu werden. Wo eine Angabe nicht aus dem Inventar belegt ist, ist sie als Richtwert oder Schätzung markiert.

## Lizenz und Weitergabe

Dieser Standard steht unter der Lizenz [Creative Commons Namensnennung - Weitergabe unter gleichen Bedingungen 4.0 International (CC BY-SA 4.0)](https://creativecommons.org/licenses/by-sa/4.0/deed.de). Jeder WJ-Kreis und jede WJ-Struktur (Landes- und Bundesverband) darf das Paket damit frei nutzen, kopieren und an die eigenen Verhältnisse anpassen. Drei Bedingungen gelten dabei:

1. **Namensnennung**: "Michael Gajda (michaelgajda.de) / Wirtschaftsjunioren Konstanz-Hegau", mit Lizenzhinweis und nach Möglichkeit einem Verweis auf die Quelle.
2. **Änderungen kennzeichnen**: Wer das Paket anpasst, vermerkt das (ein Satz genügt, etwa "angepasst für WJ Musterkreis, 2026").
3. **Weitergabe unter gleichen Bedingungen**: Abgewandelte Fassungen werden unter derselben Lizenz weitergegeben und bleiben damit ihrerseits für alle Kreise frei.

Rückfragen, Korrekturen und Erfahrungsberichte aus Nachbauten gehen an das Digitalressort von WJ Konstanz-Hegau; jeder gemeldete Stolperstein macht den Standard für den nächsten Kreis besser.
