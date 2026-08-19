#!/usr/bin/env bash
# ============================================================================
# 03-nextcloud-struktur.sh - Gruppen, Gruppenordner, Apps, Konten
# (WJ-Kreis-Digital-Standard)
# ============================================================================
# Generalisiert aus dem Referenz-Script setup-demo-11.sh (plus Konten- und
# SMTP-Muster aus post-install.sh). Ausfuehrung als root auf dem Server,
# NACH 02-nextcloud-docker.sh. Idempotent: doppelte Laeufe legen nichts
# doppelt an (occ meldet Duplikate, das Script wertet das als "schon da").
#
# Was es tut:
#   1. Basis-Konfiguration (Telefon-Region, Wartungsfenster)
#   2. Apps installieren und aktivieren
#   3. Gruppen aus STANDARD_GRUPPEN anlegen
#   4. Gruppenordner-Matrix des Standards (Kapitel 02 Abschnitt 4)
#   5. Initiale Admin-Konten aus INITIAL_ADMIN_USERS (Passwoerter serverseitig)
#   6. Leads aus GRUPPEN_LEADS in ihre Gruppen
#   7. Default-Quota aus USER_QUOTA_DEFAULT
#   8. SMTP-Konfiguration (Passwort per Abfrage ohne Echo, nie im Log)
#
# Bewusst NICHT hier: Collabora-Anbindung (Kapitel 03, Co-Tenant-Setup) und
# Flow/n8n (Kapitel 05). Optional setzt der Schalter COLLABORA_WOPI_SETZEN=ja
# die WOPI-URL auf https://OFFICE_DOMAIN, wenn Collabora schon laeuft.
# ============================================================================
set -uo pipefail   # kein -e: einzelne occ-Duplikat-Fehler sind hier erwartbar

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
brauche KREIS_NAME INSTANZ_SLUG STANDARD_GRUPPEN INITIAL_ADMIN_USERS GRUPPEN_LEADS USER_QUOTA_DEFAULT

if [ "$(id -u)" -ne 0 ]; then
  echo "FEHLER: Bitte als root ausfuehren." >&2
  exit 1
fi

# Container-Name folgt der Compose-Konvention <projekt>-app-1; Projektname ist
# das Instanz-Verzeichnis. Referenz-Kreis: wjhcloud-app-1.
NC_CONTAINER="${INSTANZ_SLUG}-app-1"
INSTANZ_DIR="/srv/${INSTANZ_SLUG}"
OCC="docker exec -u www-data ${NC_CONTAINER} php occ"

if ! docker inspect "$NC_CONTAINER" >/dev/null 2>&1; then
  echo "FEHLER: Container ${NC_CONTAINER} laeuft nicht. Erst 02-nextcloud-docker.sh ausfuehren." >&2
  exit 1
fi

# App-Set des Standards (Kapitel 02); per Env NC_APPS ueberschreibbar.
NC_APPS="${NC_APPS:-calendar contacts circles deck forms groupfolders guests mail notes polls richdocuments spreed tasks announcementbanner twofactor_totp}"

hat_gruppe() {  # steht die Gruppe im konfigurierten Gruppenset?
  echo " ${STANDARD_GRUPPEN} " | grep -qF " $1 "
}

echo "=== Struktur-Setup fuer ${KREIS_NAME} (${NC_CONTAINER}) ==="

# ---------------------------------------------------------------------------
# 1. Basis-Konfiguration
# ---------------------------------------------------------------------------
echo "### 1. Basis-Konfiguration"
$OCC config:system:set default_phone_region --value DE >/dev/null
$OCC config:system:set maintenance_window_start --type integer --value 1 >/dev/null
echo "  default_phone_region=DE, maintenance_window_start=1"

# ---------------------------------------------------------------------------
# 2. Apps
# ---------------------------------------------------------------------------
echo "### 2. Apps"
for app in $NC_APPS; do
  $OCC app:install --keep-disabled "$app" >/dev/null 2>&1
  $OCC app:enable "$app" 2>&1 | tail -1
done

# ---------------------------------------------------------------------------
# 3. Gruppen
# ---------------------------------------------------------------------------
echo "### 3. Gruppen"
for g in $STANDARD_GRUPPEN; do
  $OCC group:add "$g" 2>&1 | tail -1
done

# ---------------------------------------------------------------------------
# 4. Gruppenordner-Matrix (Standard, Kapitel 02 Abschnitt 4)
# ---------------------------------------------------------------------------
# Ordnernamen per Env ORDNER_01..ORDNER_09 ueberschreibbar; eine feste
# Schreibweise durchhalten (Identifier-Regel, Umlaut-Befund im Inventar).
echo "### 4. Gruppenordner"
ORDNER_01="${ORDNER_01:-01_Allgemeines & Vorlagen}"
ORDNER_02="${ORDNER_02:-02_Vorstand & Geschaeftsfuehrung}"
ORDNER_03="${ORDNER_03:-03_Finanzen}"
ORDNER_04="${ORDNER_04:-04_Mitglieder & Interessenten}"
ORDNER_05="${ORDNER_05:-05_Stabsstellen}"
ORDNER_06="${ORDNER_06:-06_Arbeitskreise}"
ORDNER_07="${ORDNER_07:-07_Sonderprojekte}"
ORDNER_08="${ORDNER_08:-08_Archiv}"
ORDNER_09="${ORDNER_09:-09_Fotos}"

gf_id() {  # Ordner-ID immer live ermitteln, nie cachen (Inventar-Befund 3)
  $OCC groupfolders:list | grep -F "$1" | head -1 | awk -F'|' '{print $2}' | tr -dc '0-9'
}
gf_ensure() {  # anlegen falls fehlt, ID ausgeben
  local name="$1" id
  id=$(gf_id "$name")
  if [ -z "$id" ]; then
    id=$($OCC groupfolders:create "$name" | tr -dc '0-9')
    echo "  angelegt: $name (id=$id)" >&2
  else
    echo "  existiert: $name (id=$id)" >&2
  fi
  echo "$id"
}
full() {  # Ordner-ID, Gruppe: Vollzugriff (nur fuer konfigurierte Gruppen)
  hat_gruppe "$2" || { echo "  WARNUNG: Gruppe $2 nicht in STANDARD_GRUPPEN, ueberspringe" >&2; return 0; }
  $OCC groupfolders:group "$1" "$2" read write share delete >/dev/null
}
ro() {    # Ordner-ID, Gruppe: nur lesen
  hat_gruppe "$2" || { echo "  WARNUNG: Gruppe $2 nicht in STANDARD_GRUPPEN, ueberspringe" >&2; return 0; }
  $OCC groupfolders:group "$1" "$2" read >/dev/null
}

F01=$(gf_ensure "$ORDNER_01"); F02=$(gf_ensure "$ORDNER_02")
F03=$(gf_ensure "$ORDNER_03"); F04=$(gf_ensure "$ORDNER_04")
F05=$(gf_ensure "$ORDNER_05"); F06=$(gf_ensure "$ORDNER_06")
F07=$(gf_ensure "$ORDNER_07"); F08=$(gf_ensure "$ORDNER_08")
F09=$(gf_ensure "$ORDNER_09")

echo "  Berechtigungs-Matrix anwenden"
# 01 Allgemeines: alle lesen, admin + Vorstand schreiben
full "$F01" admin; full "$F01" Vorstand
for g in Finanzen Mitglieder_Interessenten Technik_Digitales Kommunikation \
         Internationales Events Aktive_Mitglieder Interessenten; do ro "$F01" "$g"; done
# (Referenz-Kreis KNH hatte hier zusaetzlich seine Zusatzgruppe "A-Team")

# 02 Vorstand: nur admin + Vorstand
full "$F02" admin; full "$F02" Vorstand

# 03 Finanzen: Finanzen schreibt, Vorstand liest
full "$F03" admin; full "$F03" Finanzen; ro "$F03" Vorstand

# 04 Mitglieder & Interessenten: Vorstand + Mitglieder-Ressort schreiben
full "$F04" admin; full "$F04" Vorstand; full "$F04" Mitglieder_Interessenten

# 05 Stabsstellen: Ressorts lesen auf Root, Feinrechte je Unterordner (advanced)
full "$F05" admin
for g in Vorstand Mitglieder_Interessenten Technik_Digitales Kommunikation \
         Internationales; do ro "$F05" "$g"; done
$OCC groupfolders:permissions "$F05" --enable >/dev/null 2>&1

# 06 Arbeitskreise: AK-Gruppen, Feinrechte je Unterordner (advanced)
full "$F06" admin
for g in Vorstand Events; do ro "$F06" "$g"; done
$OCC groupfolders:permissions "$F06" --enable >/dev/null 2>&1

# 07 Sonderprojekte: Vorstand schreibt, Aktive lesen, Feinrechte moeglich
full "$F07" admin; full "$F07" Vorstand; ro "$F07" Aktive_Mitglieder
$OCC groupfolders:permissions "$F07" --enable >/dev/null 2>&1

# 08 Archiv: Vorstand schreibt, Aktive lesen
full "$F08" admin; full "$F08" Vorstand; ro "$F08" Aktive_Mitglieder

# 09 Fotos: Automation (Flow-Uploads) + Vorstand schreiben, Basis liest
full "$F09" admin; full "$F09" Vorstand; full "$F09" Automation
for g in Aktive_Mitglieder Interessenten Foerderer; do ro "$F09" "$g"; done

# ---------------------------------------------------------------------------
# 5. Initiale Admin-Konten (Passwoerter serverseitig, chmod 600)
# ---------------------------------------------------------------------------
echo "### 5. Initiale Admin-Konten"
CREDS="${INSTANZ_DIR}/initial-user-credentials.txt"
touch "$CREDS" && chmod 600 "$CREDS"
for eintrag in $INITIAL_ADMIN_USERS; do
  user="${eintrag%%:*}"; mail="${eintrag#*:}"
  if $OCC user:info "$user" >/dev/null 2>&1; then
    echo "  existiert: $user"
    continue
  fi
  # Muster aus post-install.sh: Passwort via openssl rand, Uebergabe nur per
  # Env in den Container, Ablage nur in der 600er-Datei. Nie ins Log echoen.
  pw=$(openssl rand -base64 15 | tr -d '/+=')
  docker exec -e OC_PASS="$pw" -u www-data "$NC_CONTAINER" \
    php occ user:add --password-from-env --group admin "$user" >/dev/null
  $OCC user:setting "$user" settings email "$mail" >/dev/null
  printf '%s (%s): %s\n' "$user" "$mail" "$pw" >> "$CREDS"
  unset pw
  echo "  angelegt: $user (Passwort in $CREDS)"
done
echo "  Zugangsdaten NUR in $CREDS (chmod 600, root). Nach Uebergabe an die"
echo "  Personen (Passwort-Wechsel + 2FA) die Datei loeschen."

# ---------------------------------------------------------------------------
# 6. Leads in ihre Gruppen
# ---------------------------------------------------------------------------
echo "### 6. Gruppen-Leads"
for eintrag in $GRUPPEN_LEADS; do
  gruppe="${eintrag%%:*}"; user="${eintrag#*:}"
  if ! hat_gruppe "$gruppe"; then
    echo "  WARNUNG: Gruppe $gruppe nicht in STANDARD_GRUPPEN, ueberspringe $user"
    continue
  fi
  out=$($OCC group:adduser "$gruppe" "$user" 2>&1)
  if [ -z "$out" ]; then
    echo "  $user -> $gruppe (oder schon Mitglied)"
  else
    echo "  WARNUNG: $user -> $gruppe fehlgeschlagen: $out"
  fi
done

# ---------------------------------------------------------------------------
# 7. Default-Quota
# ---------------------------------------------------------------------------
echo "### 7. Default-Quota"
$OCC config:app:set files default_quota --value "$USER_QUOTA_DEFAULT" >/dev/null
echo "  default_quota=${USER_QUOTA_DEFAULT} (Vorstand/admin bei Bedarf per UI auf unbegrenzt)"

# ---------------------------------------------------------------------------
# 8. SMTP (Passwort ohne Echo, nie im Log)
# ---------------------------------------------------------------------------
echo "### 8. SMTP"
if [[ "${SMTP_HOST:-}" == *"<"* ]] || [ -z "${SMTP_HOST:-}" ]; then
  echo "  SMTP_HOST nicht gesetzt, ueberspringe (spaeter in der kreis.conf nachtragen)"
else
  $OCC config:system:set mail_smtpmode --value smtp >/dev/null
  $OCC config:system:set mail_smtphost --value "$SMTP_HOST" >/dev/null
  $OCC config:system:set mail_smtpport --value "$SMTP_PORT" >/dev/null
  $OCC config:system:set mail_smtpsecure --value "$SMTP_SECURE" >/dev/null
  $OCC config:system:set mail_smtpauth --value 1 --type integer >/dev/null
  $OCC config:system:set mail_smtpname --value "$SMTP_USER" >/dev/null
  $OCC config:system:set mail_from_address --value "${SMTP_FROM%%@*}" >/dev/null
  $OCC config:system:set mail_domain --value "${SMTP_FROM#*@}" >/dev/null
  # Passwort: aus Env SMTP_PASSWORT (z. B. aus eurer Secret-Ablage injiziert,
  # Key-Name siehe SMTP_PASSWORD_KEY) oder interaktiv ohne Echo abfragen.
  if [ -z "${SMTP_PASSWORT:-}" ]; then
    read -rs -p "  SMTP-Passwort fuer ${SMTP_USER} (${SMTP_PASSWORD_KEY:-Secret-Ablage}), Eingabe unsichtbar: " SMTP_PASSWORT
    echo
  fi
  if [ -n "$SMTP_PASSWORT" ]; then
    $OCC config:system:set mail_smtppassword --value "$SMTP_PASSWORT" >/dev/null
    echo "  SMTP konfiguriert (${SMTP_HOST}:${SMTP_PORT}, ${SMTP_SECURE})"
  else
    echo "  kein Passwort eingegeben, mail_smtppassword NICHT gesetzt"
  fi
  unset SMTP_PASSWORT
fi

# ---------------------------------------------------------------------------
# Optional: Collabora-WOPI-URL (nur wenn Collabora schon laeuft, Kapitel 03)
# ---------------------------------------------------------------------------
if [ "${COLLABORA_WOPI_SETZEN:-nein}" = "ja" ]; then
  echo "### Optional: Collabora"
  $OCC config:app:set richdocuments wopi_url --value "https://${OFFICE_DOMAIN}" >/dev/null
  $OCC richdocuments:activate-config
  echo "  WOPI-URL: https://${OFFICE_DOMAIN}"
fi

# ---------------------------------------------------------------------------
# Status
# ---------------------------------------------------------------------------
echo "### Status"
$OCC group:list | head -20
$OCC groupfolders:list | grep -E "^\| [0-9]" | awk -F'|' '{print $2 $3}'
echo "=== STRUKTUR-SETUP FERTIG ==="
echo "Naechster Schritt: 04-autoupdate.sh"
