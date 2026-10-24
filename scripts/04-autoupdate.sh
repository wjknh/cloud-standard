#!/usr/bin/env bash
# ============================================================================
# 04-autoupdate.sh - Naechtliches Nextcloud-Autoupdate einrichten
# (WJ-Kreis-Digital-Standard)
# ============================================================================
# Generalisiert aus dem Referenz-Script nextcloud-autoupdate.sh des
# Referenz-Kreises (dort bare-metal unter /var/www/html; hier angepasst an
# die Docker-Instanz aus 02-nextcloud-docker.sh). Ausfuehrung als root.
#
# Dieses Script ist der INSTALLER: es schreibt das eigentliche Update-Script
# mit den Werten aus der kreis.conf fest verdrahtet nach
#   /usr/local/sbin/<INSTANZ_SLUG>-autoupdate.sh        (chmod 750)
# und den Cron-Eintrag nach
#   /etc/cron.d/<INSTANZ_SLUG>-autoupdate               (Zeit: UPDATE_ZEIT)
# Log: /var/log/<INSTANZ_SLUG>-autoupdate.log
# Das Worker-Script braucht die kreis.conf zur Laufzeit NICHT (cron-sicher).
#
# Was der naechtliche Lauf tut:
#   1. App-Updates: occ app:update --all
#   2. Core-Updates: docker compose pull + up -d (Image-basiert; beim
#      offiziellen Nextcloud-Image ist das der Update-Weg statt updater.phar)
#      und warten, bis alle Healthchecks gruen sind
#   3. Self-Heal: haengengebliebene DB-Upgrades und Wartungsmodus aufloesen
#   4. Nacharbeiten: fehlende DB-Indizes/-Spalten/-Primaerschluessel, bei
#      Versionswechsel zusaetzlich maintenance:repair --include-expensive
#      (Mimetype-Migrationen), notify_push nach App-Update neu starten
#   5. Status-Zeile, Container-Zustand und Reboot-Hinweis ins Log
#
# Richtwert-Hinweis: der Image-Tag "stable" folgt auch Major-Releases. Wer
# nur Point-Releases will, pinnt in der Compose-Datei einen Major-Tag
# (z. B. nextcloud:31-apache) und hebt Majors bewusst manuell an (Kapitel 06:
# vorher manueller Lauf des Backup-Workers aus 05-backup.sh). Das naechtliche
# Backup (BACKUP_ZEIT) laeuft vor diesem Update, jedes Update setzt also auf
# einem frischen Stand auf.
# ============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# kreis.conf laden und Pflichtvariablen pruefen
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KONF="${KREIS_CONF:-$SCRIPT_DIR/kreis.conf}"
if [ ! -f "$KONF" ]; then
  echo "FEHLER: Konfigurationsdatei $KONF nicht gefunden." >&2
  echo "  cp kreis.conf.example kreis.conf && chmod 600 kreis.conf" >&2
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
brauche KREIS_NAME INSTANZ_SLUG UPDATE_ZEIT

if [ "$(id -u)" -ne 0 ]; then
  echo "FEHLER: Bitte als root ausfuehren." >&2
  exit 1
fi

if ! [[ "$UPDATE_ZEIT" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then
  echo "FEHLER: UPDATE_ZEIT muss HH:MM (24h) sein, ist: ${UPDATE_ZEIT}" >&2
  exit 1
fi
CRON_STUNDE="${UPDATE_ZEIT%%:*}"
CRON_MINUTE="${UPDATE_ZEIT#*:}"
# fuehrende Nullen entfernen (cron mag keine 08)
CRON_STUNDE=$((10#$CRON_STUNDE)); CRON_MINUTE=$((10#$CRON_MINUTE))

INSTANZ_DIR="/srv/${INSTANZ_SLUG}"
NC_CONTAINER="${INSTANZ_SLUG}-app-1"
WORKER="/usr/local/sbin/${INSTANZ_SLUG}-autoupdate.sh"
CRON_DATEI="/etc/cron.d/${INSTANZ_SLUG}-autoupdate"
LOG_DATEI="/var/log/${INSTANZ_SLUG}-autoupdate.log"

echo "=== Autoupdate-Setup fuer ${INSTANZ_SLUG} (taeglich ${UPDATE_ZEIT}) ==="

# ---------------------------------------------------------------------------
# Worker-Script schreiben (Werte beim Installieren eingesetzt, cron-sicher)
# ---------------------------------------------------------------------------
cat > "$WORKER" <<WORKER_EOF
#!/bin/bash
# Nextcloud nightly auto-update (${KREIS_NAME}, Instanz ${INSTANZ_SLUG}).
# Erzeugt von 04-autoupdate.sh; bei Aenderungen dort anpassen und neu installieren.
# Laeuft via ${CRON_DATEI} als root. Log: ${LOG_DATEI}
set -u

COMPOSE="docker compose -f ${INSTANZ_DIR}/docker-compose.yml"
OCC="docker exec -u www-data ${NC_CONTAINER} php occ"

echo "===== \$(date -Is) autoupdate start ====="
version_vorher=\$(\$OCC status 2>/dev/null | awk '/versionstring/ {print \$3}')

echo "--- app updates"
app_ausgabe=\$(\$OCC app:update --all 2>&1)
echo "\$app_ausgabe"

echo "--- core update (image pull, Tag siehe docker-compose.yml)"
\$COMPOSE pull --quiet
# --wait: erst weiter, wenn alle Healthchecks gruen sind (max. 10 Minuten)
\$COMPOSE up -d --wait --wait-timeout 600

# Self-heal: haengengebliebene Upgrades zu Ende fuehren.
status=\$(\$OCC status 2>/dev/null)
if echo "\$status" | grep -q "needsDbUpgrade: true"; then
  echo "--- self-heal: needsDbUpgrade erkannt, occ upgrade laeuft"
  \$OCC upgrade
fi
if \$OCC status 2>/dev/null | grep -q "maintenance: true"; then
  echo "--- self-heal: Wartungsmodus noch an, wird deaktiviert"
  \$OCC maintenance:mode --off
fi

# Nacharbeiten, die Nextcloud bei Upgrades bewusst NICHT selbst macht.
# Ohne Bedarf sind die db:add-missing-* Befehle sofort fertig.
echo "--- datenbank: fehlende indizes, spalten, primaerschluessel"
\$OCC db:add-missing-indices
\$OCC db:add-missing-columns
\$OCC db:add-missing-primary-keys
version_nachher=\$(\$OCC status 2>/dev/null | awk '/versionstring/ {print \$3}')
if [ -n "\$version_nachher" ] && [ "\$version_nachher" != "\$version_vorher" ]; then
  echo "--- versionswechsel \$version_vorher -> \$version_nachher: reparatur inkl. mimetype-migration"
  \$OCC maintenance:repair --include-expensive
fi

# Das notify_push-Binary liegt im Volume; nach einem App-Update muss der
# Container das neue Binary laden.
if echo "\$app_ausgabe" | grep -q "notify_push"; then
  echo "--- notify_push aktualisiert: container neu starten"
  \$COMPOSE restart notify_push
fi

echo "--- final status"
\$OCC status | grep -E "versionstring|maintenance|needsDbUpgrade"
\$COMPOSE ps --format '{{.Service}}: {{.Status}}'

if [ -f /var/run/reboot-required ]; then
  echo "NOTE: OS-Reboot ausstehend (Kernel/libc-Update)"
fi

echo "===== \$(date -Is) autoupdate done ====="
WORKER_EOF
chmod 750 "$WORKER"
echo "  Worker: $WORKER"

# ---------------------------------------------------------------------------
# Cron-Eintrag schreiben
# ---------------------------------------------------------------------------
cat > "$CRON_DATEI" <<CRON_EOF
# Naechtliches Nextcloud-Autoupdate ${INSTANZ_SLUG} (WJ-Kreis-Digital-Standard)
# Zeit aus kreis.conf: UPDATE_ZEIT=${UPDATE_ZEIT}
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
${CRON_MINUTE} ${CRON_STUNDE} * * * root ${WORKER} >> ${LOG_DATEI} 2>&1
CRON_EOF
chmod 644 "$CRON_DATEI"
echo "  Cron: $CRON_DATEI"

# ---------------------------------------------------------------------------
# Testlauf anbieten
# ---------------------------------------------------------------------------
echo "=== AUTOUPDATE-SETUP FERTIG ==="
echo "Testlauf jetzt manuell: ${WORKER} | tee -a ${LOG_DATEI}"
echo "Log beobachten: tail -f ${LOG_DATEI}"
