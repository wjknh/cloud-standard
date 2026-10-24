# Scripts: Von-Null-Setup eines WJ-Kreis-Servers

Stand: 2026-10-24. Diese Scripts sind die ausführbare Form der Kapitel 01, 02, 06 und 07 des WJ-Kreis-Digital-Standards. Sie bringen euch von einem frischen Ubuntu-26.04-Server zu einer laufenden, strukturierten, sich selbst aktualisierenden und jede Nacht gesicherten Nextcloud. Generalisiert aus den Referenz-Scripts des Referenz-Kreises (WJ Konstanz-Hegau, Server "hafen"); alle kreisspezifischen Werte kommen aus eurer `kreis.conf`.

## Voraussetzungen

- Ein Server mit Ubuntu 26.04 LTS (Referenz: Hetzner Cloud, Root-Zugang per SSH-Key aus dem Cloud-Image).
- Eine ausgefüllte `kreis.conf` neben den Scripts:
  ```
  cp kreis.conf.example kreis.conf && chmod 600 kreis.conf
  ```
  Jedes Script bricht mit einer klaren Fehlermeldung ab, wenn Pflichtvariablen fehlen oder noch Platzhalter in `<Spitzen-Klammern>` enthalten. Schema und Validierungsregeln: `meta/variablen-schema.md`.
- Vor Script 02: DNS-A-Record `NC_DOMAIN` auf `SERVER_IP` gesetzt und propagiert (sonst scheitert certbot; ein erneuter Lauf nach dem DNS-Fix reicht).
- Keine Secrets in der conf: Passwörter entstehen serverseitig (`openssl rand`, Ablage `chmod 600`) oder kommen aus eurer Secret-Ablage (Kapitel 06, Secrets-Register).

Alle fünf Scripts sind idempotent: mehrfaches Ausführen legt nichts doppelt an und überschreibt keine erzeugten Secrets.

Die beiden `scp`/`ssh`-Zeilen unten sind die einzigen Befehle, die auf eurem lokalen Rechner laufen; sie funktionieren wortgleich unter macOS, Linux und in der Windows-PowerShell (OpenSSH ist ab Windows 10 eingebaut). Die Dateien sind bewusst einzeln aufgezählt statt als `0*.sh`, weil die PowerShell solche Platzhalter nicht auflöst. Alles ab `ssh root@<SERVER_IP>` läuft AUF dem Server und ist damit betriebssystem-unabhängig.

## Reihenfolge und Ablauf

```
ssh root@<SERVER_IP> "mkdir -p /root/setup"
scp kreis.conf 01-provision-server.sh 02-nextcloud-docker.sh 03-nextcloud-struktur.sh 04-autoupdate.sh 05-backup.sh root@<SERVER_IP>:/root/setup/
ssh root@<SERVER_IP>
cd /root/setup
bash 01-provision-server.sh          # Grundprovisionierung
# zweites Terminal: ssh <SSH_USER>@<SERVER_IP> testen, dann:
bash 01-provision-server.sh --ssh-haerten
bash 02-nextcloud-docker.sh          # Nextcloud + vHost + TLS
bash 03-nextcloud-struktur.sh        # Gruppen, Ordner, Apps, Konten
bash 04-autoupdate.sh                # nächtliche Updates
bash 05-backup.sh                    # nächtliches Backup (restic)
/usr/local/sbin/<INSTANZ_SLUG>-backup.sh                  # erster Backup-Lauf
/usr/local/sbin/<INSTANZ_SLUG>-backup.sh --restore-probe  # Rücksicherung prüfen
```

## Was jedes Script tut

### 01-provision-server.sh (Grundprovisionierung)

System-Update, Non-Root-Admin-User (`SSH_USER`, sudo-Gruppe, SSH-Key von root übernommen), Prüfung von unattended-upgrades, Firewall ufw (SSH zuerst erlauben, dann aktivieren, dann 80/443), Apache mit Reverse-Proxy-Modulen, Docker aus dem offiziellen apt-Repo (deb822-Format), certbot als Snap. Faktengrundlage mit Quellen-URLs und Verifikations-Stand: `meta/recherche-ubuntu-2604.md`.

Die SSH-Härtung (`PasswordAuthentication no`, `PermitRootLogin no`) läuft NUR mit dem Flag `--ssh-haerten` und nur, wenn der Admin-User einen SSH-Key hat. Grund: Lockout-Vermeidung. Erst den neuen Login in einem zweiten Terminal testen, dann härten.

Wichtig für alles Weitere: Docker publiziert Container-Ports per iptables an ufw vorbei. Deshalb binden alle Compose-Dateien des Standards ihre Ports nur an `127.0.0.1`; der einzige öffentliche Zugang ist der Apache-Reverse-Proxy.

### 02-nextcloud-docker.sh (Nextcloud-Instanz)

Legt `/srv/<INSTANZ_SLUG>` an, erzeugt die `.env` mit DB-, Admin- und Redis-Passwort (`openssl rand`, `chmod 600`, nur auf dem Server; fehlende Einträge werden ergänzt, vorhandene nie überschrieben) und schreibt die `docker-compose.yml` aus dem eingebauten Template (envsubst-artige Ersetzung: Kreis-Werte werden beim Schreiben eingesetzt, die Secret-Referenzen bleiben stehen und docker compose liest sie zur Laufzeit aus der `.env`). Der Stack besteht aus fünf Containern: `db` (PostgreSQL), `redis` (mit Passwort), `app` (Nextcloud), `cron` (Hintergrundjobs alle 5 Minuten) und `notify_push` (Client Push). Alle haben Healthchecks; `app` startet erst, wenn Datenbank und Redis bereit sind.

Danach stellt das Script die Hintergrundjobs auf Cron, installiert die App notify_push und startet ihren Container, aktiviert den Apache-vHost, holt das Let's-Encrypt-Zertifikat (mit HTTPS-Redirect) und stellt im TLS-vHost den HSTS-Header und den Proxy für `/push` sicher. Zum Schluss meldet `occ notify_push:setup` den Push-Dienst an Nextcloud an und testet ihn.

Wiederholbar auch auf bestehenden Instanzen: Ein erneuter Lauf bringt den Stack auf den Stand des Templates (die alte `docker-compose.yml` wird vorher gesichert, aber nur, wenn sich etwas ändert), lässt den Port-80-vHost mit dem certbot-Redirect unangetastet und startet Container nur neu, wenn sich ihre Definition geändert hat. So ist die Referenz-Demo am 2026-10-24 auf diesen Stand gekommen.

Image-Tags (`nextcloud:stable-apache`, `postgres:16-alpine`) sind Script-Defaults und per Env `NC_IMAGE`/`DB_IMAGE` übersteuerbar, ohne die conf anzufassen. Der Push-Port ist per Konvention `NC_LOCAL_PORT + 1` (übersteuerbar per Env `PUSH_LOCAL_PORT`).

### 03-nextcloud-struktur.sh (Struktur in der Nextcloud)

Basis-Konfiguration, App-Set des Standards, Gruppen aus `STANDARD_GRUPPEN`, die Gruppenordner-Matrix aus Kapitel 02 (neun Ordner, Namen per Env `ORDNER_01` bis `ORDNER_09` übersteuerbar), initiale Admin-Konten aus `INITIAL_ADMIN_USERS` (Passwörter serverseitig generiert, Ablage in `/srv/<INSTANZ_SLUG>/initial-user-credentials.txt` mit `chmod 600`; nach Übergabe und Passwort-Wechsel löschen), Lead-Zuordnung aus `GRUPPEN_LEADS`, Default-Quota aus `USER_QUOTA_DEFAULT`, SMTP-Konfiguration (Passwort per Abfrage ohne Echo oder aus der Env-Variable `SMTP_PASSWORT`, nie im Log).

Berechtigungen gehen nur an Gruppen, die in `STANDARD_GRUPPEN` stehen; alles andere wird mit Warnung übersprungen. Kreis-eigene Zusatzgruppen (der Referenz-Kreis hatte z. B. "A-Team") ergänzt ihr in `STANDARD_GRUPPEN` und vergebt die Ordner-Rechte per `occ groupfolders:group` nach.

Collabora und Flow/n8n sind bewusst nicht Teil dieses Scripts (Kapitel 03 und 05). Läuft Collabora schon, setzt `COLLABORA_WOPI_SETZEN=ja bash 03-nextcloud-struktur.sh` die WOPI-URL auf `https://OFFICE_DOMAIN`.

### 04-autoupdate.sh (nächtliche Updates)

Installer: schreibt das eigentliche Update-Script nach `/usr/local/sbin/<INSTANZ_SLUG>-autoupdate.sh` (Werte aus der conf fest verdrahtet, braucht die conf zur Laufzeit nicht) und den Cron-Eintrag nach `/etc/cron.d/<INSTANZ_SLUG>-autoupdate` mit der Zeit aus `UPDATE_ZEIT`. Der nächtliche Lauf macht App-Updates (`occ app:update --all`) und Core-Updates per Image-Pull, wartet, bis alle Healthchecks grün sind, und erledigt dann den Self-Heal (hängengebliebene DB-Upgrades und Wartungsmodus). Danach legt er fehlende DB-Indizes, -Spalten und -Primärschlüssel an, führt bei einem Versionswechsel `occ maintenance:repair --include-expensive` aus (Mimetype-Migrationen) und startet nach einem notify_push-Update den Push-Container neu. Log: `/var/log/<INSTANZ_SLUG>-autoupdate.log`.

Richtwert: der Tag `stable` folgt auch Major-Releases. Wollt ihr nur Point-Releases automatisch, pinnt in der Compose-Datei einen Major-Tag (z. B. `nextcloud:31-apache`) und hebt Majors manuell an, vorher mit einem manuellen Lauf des Backup-Workers aus Script 05 (Kapitel 06).

### 05-backup.sh (nächtliches Backup)

Installer wie Script 04: schreibt den Worker nach `/usr/local/sbin/<INSTANZ_SLUG>-backup.sh`, den Cron-Eintrag nach `/etc/cron.d/<INSTANZ_SLUG>-backup` (Zeit aus `BACKUP_ZEIT`, Default 01:45, vor `UPDATE_ZEIT` legen) und eine Logrotate-Regel. Werkzeug ist restic (verschlüsselt, dedupliziert, inkrementell), installiert ohne empfohlene Zusatzpakete. Ziel ist ein lokales Repository unter `BACKUP_ZIEL` und optional ein zweites außer Haus unter `BACKUP_OFFSITE_REPO` (z. B. Hetzner Storage Box per SFTP; dafür vorher SSH-Key-Login für root einrichten).

Der nächtliche Lauf schaltet den Wartungsmodus an, zieht einen PostgreSQL-Dump, sichert Dump, `config`, `data`, `custom_apps`, `themes`, `.env` und `docker-compose.yml` (ohne Vorschaubilder und Caches), schaltet den Wartungsmodus wieder ab (auch bei Fehlern) und hält 7 tägliche, 4 wöchentliche und 6 monatliche Stände; sonntags prüft `restic check` 10 % der Daten. Mit `--restore-probe` spielt der Worker den letzten Stand in ein temporäres Verzeichnis zurück und prüft DB-Dump und `config.php`, ohne die laufende Instanz anzufassen.

Das restic-Passwort entsteht beim ersten Lauf in `/root/<INSTANZ_SLUG>-restic-passwort` (`chmod 600`). Ohne dieses Passwort ist jedes Backup wertlos: sofort in eure Secret-Ablage übertragen (Kapitel 06).

## Rollback-Hinweise

| Script | Rollback |
|---|---|
| 01 | SSH-Härtung zurücknehmen: `rm /etc/ssh/sshd_config.d/60-wjd-haerten.conf && systemctl restart ssh`. Firewall aus: `ufw disable`. Docker-Repo raus: `rm /etc/apt/sources.list.d/docker.sources`. Der Admin-User bleibt (bewusst; löschen nur manuell mit `deluser`). |
| 02 | Instanz stoppen: `docker compose -f /srv/<INSTANZ_SLUG>/docker-compose.yml down` (Daten bleiben in den Volumes; `down -v` löscht sie ENDGÜLTIG). vHost aus: `a2dissite <INSTANZ_SLUG> && systemctl reload apache2`. Zertifikat: `certbot delete --cert-name <NC_DOMAIN>`. Die `.env` erst löschen, wenn die Volumes weg sind (das DB-Passwort steckt in beiden). |
| 03 | Struktur-Änderungen sind additiv. Einzelne Rückbauten per occ: `group:delete`, `groupfolders:delete <id>` (löscht Ordner-INHALTE mit), `user:delete`. Vorher prüfen, ob schon Daten drinliegen. |
| 04 | `rm /etc/cron.d/<INSTANZ_SLUG>-autoupdate /usr/local/sbin/<INSTANZ_SLUG>-autoupdate.sh`. Das Log darf bleiben. |
| 05 | Backup abschalten: `rm /etc/cron.d/<INSTANZ_SLUG>-backup /usr/local/sbin/<INSTANZ_SLUG>-backup.sh /etc/logrotate.d/<INSTANZ_SLUG>-backup`. Die Repositories unter `BACKUP_ZIEL` und `BACKUP_OFFSITE_REPO` erst löschen, wenn ihr sicher keinen Stand mehr braucht; das restic-Passwort aufbewahren, solange es Repositories gibt. |

Größter Einzelfehler im Betrieb ist ein kaputtes Core-Update: dafür ist das nächtliche Backup aus Script 05 die eigentliche Versicherung. Weil `BACKUP_ZEIT` vor `UPDATE_ZEIT` liegt, setzt jedes Update auf einem frischen Stand auf. Erst Backups einrichten und die Restore-Probe bestehen, dann dem Autoupdate vertrauen.

## Verifikation nach dem Durchlauf

```
ufw status                                   # aktiv, nur OpenSSH/80/443
docker ps                                    # db, redis, app, cron, notify_push laufen; Healthchecks healthy
curl -s https://<NC_DOMAIN>/status.php       # "installed":true
docker exec -u www-data <INSTANZ_SLUG>-app-1 php occ group:list
docker exec -u www-data <INSTANZ_SLUG>-app-1 php occ groupfolders:list
cat /etc/cron.d/<INSTANZ_SLUG>-autoupdate    # Zeit stimmt mit UPDATE_ZEIT
docker exec -u www-data <INSTANZ_SLUG>-app-1 php occ setupchecks   # "Cron last run" unter 10 Min., Client Push, HTTP-Header ok
docker exec -u www-data <INSTANZ_SLUG>-app-1 php occ notify_push:self-test
/usr/local/sbin/<INSTANZ_SLUG>-backup.sh --restore-probe   # endet mit RESTORE-PROBE OK
```
