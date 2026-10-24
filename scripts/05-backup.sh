#!/usr/bin/env bash
# ============================================================================
# 05-backup.sh - Naechtliches Backup der Nextcloud-Instanz (WJ-Kreis-Digital-Standard)
# ============================================================================
# Installer, Ausfuehrung als root, NACH 02-nextcloud-docker.sh. Schreibt:
#   /usr/local/sbin/<INSTANZ_SLUG>-backup.sh   (Worker, chmod 750)
#   /etc/cron.d/<INSTANZ_SLUG>-backup          (Zeit: BACKUP_ZEIT)
#   /etc/logrotate.d/<INSTANZ_SLUG>-backup     (Log monatlich rotieren)
#   /root/<INSTANZ_SLUG>-restic-passwort       (chmod 600, nur beim ersten Lauf)
#
# Werkzeug: restic (verschluesselt, dedupliziert, inkrementell). Ziel ist ein
# lokales Repository unter BACKUP_ZIEL und optional ein zweites ausser Haus
# (BACKUP_OFFSITE_REPO, z. B. Hetzner Storage Box per SFTP). Ein Backup nur
# auf demselben Server schuetzt nicht gegen "Server weg" (Kapitel 06).
#
# Was der naechtliche Lauf tut:
#   1. Wartungsmodus an (konsistenter Stand von DB und Dateien)
#   2. PostgreSQL-Dump (pg_dump -Fc) + .env + docker-compose.yml bereitlegen
#   3. restic backup: Dump, config, data, custom_apps, themes
#      (ohne Vorschaubilder und Caches, die sind regenerierbar)
#   4. Wartungsmodus aus (auch bei Fehlern, per trap)
#   5. Aufbewahrung: 7 taegliche, 4 woechentliche, 6 monatliche Staende
#   6. sonntags: restic check auf 10 % der Daten
#
# Restore-Probe (ohne die laufende Instanz anzufassen):
#   /usr/local/sbin/<INSTANZ_SLUG>-backup.sh --restore-probe
#
# Das restic-Passwort entsteht NUR auf dem Server. Ohne dieses Passwort ist
# jedes Backup wertlos: sofort nach dem ersten Lauf in eure Secret-Ablage
# uebertragen (Kapitel 06, Vault-Prinzip), nie in Chat, Mail oder Repo.
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KONF="${KREIS_CONF:-$SCRIPT_DIR/kreis.conf}"
if [ ! -f "$KONF" ]; then
  echo "FEHLER: Konfigurationsdatei $KONF nicht gefunden." >&2
  exit 1
fi
# shellcheck source=kreis.conf.example
source "$KONF"

brauche() {
  local fehlt=() v wert
  for v in "$@"; do
    wert="${!v:-}"
    if [ -z "$wert" ] || [[ "$wert" == *"<"* ]]; then fehlt+=("$v"); fi
  done
  if [ "${#fehlt[@]}" -gt 0 ]; then
    echo "FEHLER: Pflichtvariablen fehlen oder enthalten noch Platzhalter <...>:" >&2
    printf '  - %s\n' "${fehlt[@]}" >&2
    echo "Bitte in $KONF setzen. Schema: meta/variablen-schema.md" >&2
    exit 1
  fi
}
brauche KREIS_NAME INSTANZ_SLUG BACKUP_ZIEL

if [ "$(id -u)" -ne 0 ]; then
  echo "FEHLER: Bitte als root ausfuehren." >&2
  exit 1
fi

BACKUP_ZEIT="${BACKUP_ZEIT:-01:45}"
BACKUP_OFFSITE_REPO="${BACKUP_OFFSITE_REPO:-}"
if ! [[ "$BACKUP_ZEIT" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then
  echo "FEHLER: BACKUP_ZEIT muss HH:MM (24h) sein, ist: ${BACKUP_ZEIT}" >&2
  exit 1
fi
CRON_STUNDE=$((10#${BACKUP_ZEIT%%:*})); CRON_MINUTE=$((10#${BACKUP_ZEIT#*:}))

INSTANZ_DIR="/srv/${INSTANZ_SLUG}"
WORKER="/usr/local/sbin/${INSTANZ_SLUG}-backup.sh"
CRON_DATEI="/etc/cron.d/${INSTANZ_SLUG}-backup"
LOG_DATEI="/var/log/${INSTANZ_SLUG}-backup.log"
PASSWORT_DATEI="/root/${INSTANZ_SLUG}-restic-passwort"
VOLUME="${INSTANZ_SLUG}_nextcloud"   # Compose-Konvention <projekt>_<volume>

if ! docker volume inspect "$VOLUME" >/dev/null 2>&1; then
  echo "FEHLER: Docker-Volume ${VOLUME} fehlt. Erst 02-nextcloud-docker.sh ausfuehren." >&2
  exit 1
fi

echo "=== Backup-Setup fuer ${INSTANZ_SLUG} (taeglich ${BACKUP_ZEIT}) ==="

# ---------------------------------------------------------------------------
# 1. restic installieren, Passwort und Repositories anlegen
# ---------------------------------------------------------------------------
echo "### 1. restic"
# --no-install-recommends: die Empfehlungen ziehen javascript-common, das sonst
# global auf allen Apache-vHosts /javascript freischaltet.
command -v restic >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends restic
restic version

if [ ! -s "$PASSWORT_DATEI" ]; then
  ( umask 077; openssl rand -base64 48 | tr -d '/+=\n' > "$PASSWORT_DATEI" )
  echo "  restic-Passwort erzeugt: $PASSWORT_DATEI (chmod 600)"
  echo "  >>> JETZT in eure Secret-Ablage uebertragen. Ohne Passwort kein Restore. <<<"
else
  echo "  restic-Passwort vorhanden, bleibt"
fi
export RESTIC_PASSWORD_FILE="$PASSWORT_DATEI"

repo_sicherstellen() {  # REPO
  if restic -r "$1" cat config >/dev/null 2>&1; then
    echo "  Repository vorhanden: $1"
  else
    restic -r "$1" init
    echo "  Repository angelegt: $1"
  fi
}
mkdir -p "$BACKUP_ZIEL"; chmod 700 "$BACKUP_ZIEL"
repo_sicherstellen "$BACKUP_ZIEL"
if [ -n "$BACKUP_OFFSITE_REPO" ]; then
  # SFTP-Ziele brauchen vorher SSH-Key-Login fuer root (Kapitel 06, Backup).
  repo_sicherstellen "$BACKUP_OFFSITE_REPO"
else
  echo "  WARNUNG: kein BACKUP_OFFSITE_REPO gesetzt, Backup liegt nur auf diesem Server"
fi

# ---------------------------------------------------------------------------
# 2. Worker-Script schreiben (Werte beim Installieren eingesetzt, cron-sicher)
# ---------------------------------------------------------------------------
echo "### 2. Worker"
cat > "$WORKER" <<WORKER_EOF
#!/bin/bash
# Naechtliches Nextcloud-Backup (${KREIS_NAME}, Instanz ${INSTANZ_SLUG}).
# Erzeugt von 05-backup.sh; bei Aenderungen dort anpassen und neu installieren.
# Laeuft via ${CRON_DATEI} als root. Log: ${LOG_DATEI}
# Aufruf mit --restore-probe: letzten Stand probeweise zurueckspielen und pruefen.
set -euo pipefail

export RESTIC_PASSWORD_FILE="${PASSWORT_DATEI}"
REPOS=("${BACKUP_ZIEL}")
[ -n "${BACKUP_OFFSITE_REPO}" ] && REPOS+=("${BACKUP_OFFSITE_REPO}")
OCC="docker exec -u www-data ${INSTANZ_SLUG}-app-1 php occ"
VOL=\$(docker volume inspect ${VOLUME} -f '{{.Mountpoint}}')
STAGE="${INSTANZ_DIR}/backup-stage"

restore_probe() {
  local tmp db_image tabellen
  tmp=\$(mktemp -d /var/tmp/${INSTANZ_SLUG}-restore-probe.XXXXXX)
  trap 'rm -rf "\$tmp"' RETURN
  echo "--- restore-probe aus \${REPOS[0]} nach \$tmp"
  restic -r "\${REPOS[0]}" restore latest --target "\$tmp" \\
    --include "\$STAGE/nextcloud-db.dump" --include "\$VOL/config/config.php"
  test -s "\$tmp\$STAGE/nextcloud-db.dump"
  db_image=\$(docker inspect ${INSTANZ_SLUG}-db-1 -f '{{.Config.Image}}')
  tabellen=\$(docker run --rm -v "\$tmp\$STAGE:/r:ro" "\$db_image" pg_restore --list /r/nextcloud-db.dump | grep -c "TABLE DATA")
  echo "    DB-Dump lesbar: \$tabellen Tabellen mit Daten"
  [ "\$tabellen" -gt 50 ]
  grep -q "'instanceid'" "\$tmp\$VOL/config/config.php"
  echo "    config.php wiederhergestellt und vollstaendig"
  echo "RESTORE-PROBE OK"
}

if [ "\${1:-}" = "--restore-probe" ]; then
  restore_probe
  exit 0
fi

echo "===== \$(date -Is) backup start ====="
install -d -m 700 "\$STAGE"

\$OCC maintenance:mode --on
trap '\$OCC maintenance:mode --off >/dev/null 2>&1 || true' EXIT

echo "--- datenbank-dump"
docker exec ${INSTANZ_SLUG}-db-1 pg_dump -U nextcloud -d nextcloud -Fc > "\$STAGE/nextcloud-db.dump"
cp -a ${INSTANZ_DIR}/.env ${INSTANZ_DIR}/docker-compose.yml "\$STAGE/"

for repo in "\${REPOS[@]}"; do
  echo "--- restic backup -> \$repo"
  restic -r "\$repo" backup --host ${INSTANZ_SLUG} --tag nextcloud \\
    "\$STAGE" "\$VOL/config" "\$VOL/data" "\$VOL/custom_apps" "\$VOL/themes" \\
    --exclude "\$VOL/data/appdata_*/preview" \\
    --exclude "\$VOL/data/*/cache" \\
    --exclude "\$VOL/data/updater-*"
done

\$OCC maintenance:mode --off
trap - EXIT

for repo in "\${REPOS[@]}"; do
  echo "--- aufbewahrung \$repo"
  restic -r "\$repo" forget --host ${INSTANZ_SLUG} --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
  if [ "\$(date +%u)" = 7 ]; then
    echo "--- woechentliche pruefung \$repo"
    restic -r "\$repo" check --read-data-subset=10%
  fi
done

echo "===== \$(date -Is) backup done ====="
WORKER_EOF
chmod 750 "$WORKER"
bash -n "$WORKER"
echo "  Worker: $WORKER"

# ---------------------------------------------------------------------------
# 3. Cron und Logrotate
# ---------------------------------------------------------------------------
echo "### 3. Cron und Logrotate"
cat > "$CRON_DATEI" <<CRON_EOF
# Naechtliches Nextcloud-Backup ${INSTANZ_SLUG} (WJ-Kreis-Digital-Standard)
# Zeit aus kreis.conf: BACKUP_ZEIT=${BACKUP_ZEIT} (vor UPDATE_ZEIT legen)
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
${CRON_MINUTE} ${CRON_STUNDE} * * * root ${WORKER} >> ${LOG_DATEI} 2>&1
CRON_EOF
chmod 644 "$CRON_DATEI"
cat > "/etc/logrotate.d/${INSTANZ_SLUG}-backup" <<ROTATE_EOF
${LOG_DATEI} {
    monthly
    rotate 12
    compress
    missingok
    notifempty
}
ROTATE_EOF
echo "  Cron: $CRON_DATEI"

echo "=== BACKUP-SETUP FERTIG ==="
echo "Ersten Lauf jetzt manuell: ${WORKER} | tee -a ${LOG_DATEI}"
echo "Danach Restore-Probe:      ${WORKER} --restore-probe"
echo "restic-Passwort in die Secret-Ablage uebertragen: ${PASSWORT_DATEI}"
