#!/usr/bin/env bash
# ============================================================================
# 02-nextcloud-docker.sh - Nextcloud-Instanz aufsetzen (WJ-Kreis-Digital-Standard)
# ============================================================================
# Generalisiert aus den Referenz-Scripts bootstrap.sh + docker-compose.yml
# des Referenz-Kreises. Ausfuehrung als root, NACH 01-provision-server.sh.
#
# Was es tut:
#   1. Instanz-Verzeichnis /srv/<INSTANZ_SLUG> anlegen
#   2. Secrets serverseitig erzeugen (.env via openssl rand, chmod 600)
#   3. docker-compose.yml aus dem eingebauten Template erzeugen
#      (envsubst-artige Ersetzung ueber Shell-Expansion im Heredoc)
#   4. Container starten und auf die Nextcloud-Installation warten
#   5. Apache-vHost erzeugen und aktivieren
#   6. Let's-Encrypt-Zertifikat via certbot --apache
#
# Voraussetzung: DNS-A-Record NC_DOMAIN -> SERVER_IP ist gesetzt und
# propagiert, sonst schlaegt certbot fehl (Script bricht dann dort ab;
# erneuter Lauf nach DNS-Fix reicht, alles davor ist idempotent).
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
brauche KREIS_NAME BASIS_DOMAIN NC_DOMAIN ADMIN_EMAIL INSTANZ_SLUG NC_LOCAL_PORT NC_ADMIN_USER

if [ "$(id -u)" -ne 0 ]; then
  echo "FEHLER: Bitte als root ausfuehren." >&2
  exit 1
fi

# Abgeleitete Werte (Konvention, siehe variablen-schema.md Abschnitt
# "Nicht in der kreis.conf"). Referenz-Kreis als Beispiel im Kommentar.
INSTANZ_DIR="/srv/${INSTANZ_SLUG}"                     # Referenz: /srv/wjhcloud
VHOST_DATEI="/etc/apache2/sites-available/${INSTANZ_SLUG}.conf"
NC_IMAGE="${NC_IMAGE:-nextcloud:stable-apache}"        # per Env ueberschreibbar
DB_IMAGE="${DB_IMAGE:-postgres:16-alpine}"

echo "=== Nextcloud-Setup: ${INSTANZ_SLUG} auf ${NC_DOMAIN} ==="

# ---------------------------------------------------------------------------
# 1. + 2. Instanz-Verzeichnis und Secrets (.env, nur serverseitig, chmod 600)
# ---------------------------------------------------------------------------
echo "### 1. Instanz-Verzeichnis und Secrets"
mkdir -p "$INSTANZ_DIR"
cd "$INSTANZ_DIR"
if [ ! -f .env ]; then
  # Muster aus dem Referenz-bootstrap: Passwoerter entstehen NUR hier,
  # landen nie in kreis.conf, nie im Chat, nie im Repo.
  printf 'DB_PASSWORD=%s\nADMIN_PASSWORD=%s\n' \
    "$(openssl rand -base64 24 | tr -d '/+=')" \
    "$(openssl rand -base64 18 | tr -d '/+=')" > .env
  chmod 600 .env
  echo "  .env erzeugt (chmod 600)"
else
  echo "  .env existiert schon, bleibt unangetastet"
fi

# ---------------------------------------------------------------------------
# 3. docker-compose.yml aus Template erzeugen
# ---------------------------------------------------------------------------
# Heredoc OHNE Quoting: ${NC_DOMAIN} usw. werden beim Schreiben ersetzt
# (envsubst-artig). \${DB_PASSWORD} und \${ADMIN_PASSWORD} bleiben escaped
# stehen: die liest docker compose zur Laufzeit aus der .env.
echo "### 2. docker-compose.yml"
cat > docker-compose.yml <<COMPOSE
# ${KREIS_NAME}: Nextcloud-Instanz ${INSTANZ_SLUG} in ${INSTANZ_DIR}
# Erzeugt von 02-nextcloud-docker.sh. Secrets in .env daneben (chmod 600).
services:
  db:
    image: ${DB_IMAGE}
    restart: always
    environment:
      POSTGRES_DB: nextcloud
      POSTGRES_USER: nextcloud
      POSTGRES_PASSWORD: \${DB_PASSWORD}
    volumes:
      - db:/var/lib/postgresql/data

  redis:
    image: redis:alpine
    restart: always

  app:
    image: ${NC_IMAGE}
    restart: always
    depends_on:
      - db
      - redis
    ports:
      # Nur localhost binden: Docker umgeht sonst ufw (siehe Script 01).
      # Der Apache-Reverse-Proxy ist der einzige oeffentliche Zugang.
      - "127.0.0.1:${NC_LOCAL_PORT}:80"
    environment:
      POSTGRES_HOST: db
      POSTGRES_DB: nextcloud
      POSTGRES_USER: nextcloud
      POSTGRES_PASSWORD: \${DB_PASSWORD}
      REDIS_HOST: redis
      NEXTCLOUD_ADMIN_USER: ${NC_ADMIN_USER}
      NEXTCLOUD_ADMIN_PASSWORD: \${ADMIN_PASSWORD}
      NEXTCLOUD_TRUSTED_DOMAINS: ${NC_DOMAIN}
      OVERWRITEPROTOCOL: https
      OVERWRITEHOST: ${NC_DOMAIN}
      OVERWRITECLIURL: https://${NC_DOMAIN}
      TRUSTED_PROXIES: 172.16.0.0/12
      APACHE_DISABLE_REWRITE_IP: 1
    volumes:
      - nextcloud:/var/www/html

volumes:
  db:
  nextcloud:
COMPOSE
echo "  geschrieben: ${INSTANZ_DIR}/docker-compose.yml"

# ---------------------------------------------------------------------------
# 4. Container starten und auf die Installation warten
# ---------------------------------------------------------------------------
echo "### 3. Container starten"
docker compose up -d --quiet-pull

echo "  warte auf Nextcloud-Installation (max. 5 Minuten)..."
for i in $(seq 1 60); do
  if curl -sf "http://127.0.0.1:${NC_LOCAL_PORT}/status.php" | grep -q '"installed":true'; then
    break
  fi
  sleep 5
done
if ! curl -sf "http://127.0.0.1:${NC_LOCAL_PORT}/status.php" | grep -q '"installed":true'; then
  echo "FEHLER: Nextcloud meldet nach 5 Minuten nicht installed:true." >&2
  echo "  Logs pruefen: docker compose -f ${INSTANZ_DIR}/docker-compose.yml logs app" >&2
  exit 1
fi
curl -s "http://127.0.0.1:${NC_LOCAL_PORT}/status.php"; echo

# ---------------------------------------------------------------------------
# 5. Apache-vHost (Port 80; certbot ergaenzt den SSL-vHost + Redirect)
# ---------------------------------------------------------------------------
echo "### 4. Apache-vHost"
cat > "$VHOST_DATEI" <<VHOST
<VirtualHost *:80>
    ServerName ${NC_DOMAIN}
    ServerAdmin ${ADMIN_EMAIL}

    ProxyPreserveHost On
    ProxyPass / http://127.0.0.1:${NC_LOCAL_PORT}/
    ProxyPassReverse / http://127.0.0.1:${NC_LOCAL_PORT}/

    RequestHeader set X-Forwarded-Proto "https"
    RequestHeader set X-Forwarded-Host "${NC_DOMAIN}"

    ErrorLog \${APACHE_LOG_DIR}/${INSTANZ_SLUG}-error.log
    CustomLog \${APACHE_LOG_DIR}/${INSTANZ_SLUG}-access.log combined
</VirtualHost>
VHOST
a2ensite -q "${INSTANZ_SLUG}"
apache2ctl configtest
systemctl reload apache2
echo "  vHost aktiv: $VHOST_DATEI"

# ---------------------------------------------------------------------------
# 6. Let's-Encrypt-Zertifikat
# ---------------------------------------------------------------------------
echo "### 5. TLS-Zertifikat"
if [ -d "/etc/letsencrypt/live/${NC_DOMAIN}" ]; then
  echo "  Zertifikat existiert schon, certbot renew uebernimmt die Verlaengerung"
else
  certbot --apache -d "${NC_DOMAIN}" --non-interactive --agree-tos -m "${ADMIN_EMAIL}"
fi
systemctl reload apache2

echo "=== NEXTCLOUD-SETUP FERTIG ==="
echo "Login: https://${NC_DOMAIN} als ${NC_ADMIN_USER}"
echo "Das Admin-Passwort steht NUR in ${INSTANZ_DIR}/.env (chmod 600, root)."
echo "Naechster Schritt: 03-nextcloud-struktur.sh"
