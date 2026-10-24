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
#      (envsubst-artige Ersetzung ueber Shell-Expansion im Heredoc):
#      db, redis (mit Passwort), app, cron (Hintergrundjobs), notify_push,
#      alle mit Healthchecks und geordnetem Start
#   4. Container starten und auf die Nextcloud-Installation warten
#   5. Hintergrundjobs auf Cron stellen, Client Push (notify_push) einrichten
#   6. Apache-vHost erzeugen (nur beim ersten Lauf) und aktivieren
#   7. Let's-Encrypt-Zertifikat via certbot --apache, danach im SSL-vHost
#      sicherstellen: HSTS-Header und Push-Proxy (idempotent)
#
# Voraussetzung: DNS-A-Record NC_DOMAIN -> SERVER_IP ist gesetzt und
# propagiert, sonst schlaegt certbot fehl (Script bricht dann dort ab;
# erneuter Lauf nach DNS-Fix reicht, alles davor ist idempotent).
#
# Wiederholbar: Ein erneuter Lauf auf einer bestehenden Instanz bringt den
# Compose-Stack auf den Stand dieses Templates, ergaenzt fehlende Secrets in
# der .env und laesst vorhandene Secrets, Daten und den certbot-Redirect im
# Port-80-vHost unangetastet.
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
SSL_VHOST_DATEI="/etc/apache2/sites-available/${INSTANZ_SLUG}-le-ssl.conf"  # legt certbot an
NC_IMAGE="${NC_IMAGE:-nextcloud:stable-apache}"        # per Env ueberschreibbar
DB_IMAGE="${DB_IMAGE:-postgres:16-alpine}"
# Client Push lauscht direkt neben Nextcloud; per Env ueberschreibbar.
PUSH_LOCAL_PORT="${PUSH_LOCAL_PORT:-$((NC_LOCAL_PORT + 1))}"   # Referenz: 8086
# notify_push liefert Binaries je CPU-Architektur (Hetzner CX: x86_64, CAX: aarch64).
PUSH_ARCH="$(uname -m)"
HSTS_HEADER='Header always set Strict-Transport-Security "max-age=31536000; includeSubDomains"'

echo "=== Nextcloud-Setup: ${INSTANZ_SLUG} auf ${NC_DOMAIN} ==="

# ---------------------------------------------------------------------------
# 1. + 2. Instanz-Verzeichnis und Secrets (.env, nur serverseitig, chmod 600)
# ---------------------------------------------------------------------------
echo "### 1. Instanz-Verzeichnis und Secrets"
mkdir -p "$INSTANZ_DIR"
cd "$INSTANZ_DIR"
# Muster aus dem Referenz-bootstrap: Passwoerter entstehen NUR hier,
# landen nie in kreis.conf, nie im Chat, nie im Repo. Fehlende Eintraege
# werden ergaenzt, vorhandene nie ueberschrieben (Upgrade-Pfad fuer
# Instanzen, die vor REDIS_PASSWORD aufgesetzt wurden).
touch .env
chmod 600 .env
secret_sicherstellen() {  # NAME, Laenge in Bytes fuer openssl rand
  if grep -q "^$1=" .env; then
    echo "  .env: $1 vorhanden, bleibt"
  else
    printf '%s=%s\n' "$1" "$(openssl rand -base64 "$2" | tr -d '/+=')" >> .env
    echo "  .env: $1 erzeugt"
  fi
}
secret_sicherstellen DB_PASSWORD 24
secret_sicherstellen ADMIN_PASSWORD 18
secret_sicherstellen REDIS_PASSWORD 32

# ---------------------------------------------------------------------------
# 3. docker-compose.yml aus Template erzeugen
# ---------------------------------------------------------------------------
# Heredoc OHNE Quoting: ${NC_DOMAIN} usw. werden beim Schreiben ersetzt
# (envsubst-artig). \${DB_PASSWORD}, \${ADMIN_PASSWORD} und \${REDIS_PASSWORD}
# bleiben escaped stehen: die liest docker compose zur Laufzeit aus der .env.
# \$\$ wird in der Compose-Datei zu \$\$ und erst im Container zu \$ (Healthchecks).
echo "### 2. docker-compose.yml"
cat > docker-compose.yml.neu <<COMPOSE
# ${KREIS_NAME}: Nextcloud-Instanz ${INSTANZ_SLUG} in ${INSTANZ_DIR}
# Erzeugt von 02-nextcloud-docker.sh. Secrets in .env daneben (chmod 600).
# Aenderungen bitte im Script machen und neu erzeugen, nicht hier.

# Gemeinsame Umgebung fuer alle Container, die Nextcloud-Code ausfuehren
# (app und cron). Das Image liest REDIS_* und die Proxy-Werte bei jedem
# Start, deshalb muss der cron-Container sie genauso kennen wie app.
x-nextcloud-env: &nextcloud-env
  POSTGRES_HOST: db
  POSTGRES_DB: nextcloud
  POSTGRES_USER: nextcloud
  POSTGRES_PASSWORD: \${DB_PASSWORD}
  REDIS_HOST: redis
  REDIS_HOST_PASSWORD: \${REDIS_PASSWORD}
  NEXTCLOUD_ADMIN_USER: ${NC_ADMIN_USER}
  NEXTCLOUD_ADMIN_PASSWORD: \${ADMIN_PASSWORD}
  NEXTCLOUD_TRUSTED_DOMAINS: ${NC_DOMAIN}
  OVERWRITEPROTOCOL: https
  OVERWRITEHOST: ${NC_DOMAIN}
  OVERWRITECLIURL: https://${NC_DOMAIN}
  TRUSTED_PROXIES: 172.16.0.0/12
  APACHE_DISABLE_REWRITE_IP: 1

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
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U nextcloud -d nextcloud"]
      interval: 10s
      timeout: 5s
      retries: 10

  redis:
    image: redis:alpine
    restart: always
    # Passwort auch im internen Docker-Netz: Verteidigung in der Tiefe.
    command: ["sh", "-c", "exec redis-server --requirepass \"\$\$REDIS_PASSWORD\""]
    environment:
      REDIS_PASSWORD: \${REDIS_PASSWORD}
    healthcheck:
      test: ["CMD-SHELL", "redis-cli --no-auth-warning -a \"\$\$REDIS_PASSWORD\" ping | grep -q PONG"]
      interval: 10s
      timeout: 5s
      retries: 10

  app:
    image: ${NC_IMAGE}
    restart: always
    depends_on:
      db:
        condition: service_healthy
      redis:
        condition: service_healthy
    ports:
      # Nur localhost binden: Docker umgeht sonst ufw (siehe Script 01).
      # Der Apache-Reverse-Proxy ist der einzige oeffentliche Zugang.
      - "127.0.0.1:${NC_LOCAL_PORT}:80"
    environment: *nextcloud-env
    volumes:
      - nextcloud:/var/www/html
    healthcheck:
      test: ["CMD-SHELL", "curl -fsS -o /dev/null http://localhost/status.php"]
      interval: 30s
      timeout: 10s
      retries: 5
      start_period: 5m

  # Hintergrundjobs (Aufraeumen, Benachrichtigungen, Papierkorb, Versionen).
  # Ohne diesen Container laufen sie im Cron-Modus NIE.
  cron:
    image: ${NC_IMAGE}
    restart: always
    entrypoint: /cron.sh
    depends_on:
      app:
        condition: service_healthy
    environment: *nextcloud-env
    volumes:
      - nextcloud:/var/www/html

  # Client Push: Clients und Talk erfahren Aenderungen sofort statt per Polling.
  # Das Binary kommt mit der App notify_push ins Volume; Schritt 4 installiert sie.
  notify_push:
    image: ${NC_IMAGE}
    restart: always
    entrypoint: ["/var/www/html/custom_apps/notify_push/bin/${PUSH_ARCH}/notify_push"]
    depends_on:
      app:
        condition: service_healthy
    ports:
      - "127.0.0.1:${PUSH_LOCAL_PORT}:7867"
    environment:
      DATABASE_URL: postgres://nextcloud:\${DB_PASSWORD}@db/nextcloud
      DATABASE_PREFIX: oc_
      REDIS_URL: redis://:\${REDIS_PASSWORD}@redis
      NEXTCLOUD_URL: http://app
      PORT: 7867
    volumes:
      - nextcloud:/var/www/html:ro

volumes:
  db:
  nextcloud:
COMPOSE
docker compose -f docker-compose.yml.neu config --quiet
if [ -f docker-compose.yml ] && cmp -s docker-compose.yml docker-compose.yml.neu; then
  rm -f docker-compose.yml.neu
  echo "  docker-compose.yml ist schon auf Template-Stand"
else
  if [ -f docker-compose.yml ]; then
    cp -a docker-compose.yml "docker-compose.yml.vorher-$(date +%Y%m%d-%H%M%S)"
    echo "  bestehende docker-compose.yml gesichert"
  fi
  mv docker-compose.yml.neu docker-compose.yml
  echo "  geschrieben und geprueft: ${INSTANZ_DIR}/docker-compose.yml"
fi

# ---------------------------------------------------------------------------
# 4. Container starten und auf die Installation warten
# ---------------------------------------------------------------------------
# notify_push startet erst in Schritt 4b, wenn die App (und damit das
# Binary) installiert ist.
echo "### 3. Container starten"
docker compose up -d --quiet-pull db redis app cron

echo "  warte auf Nextcloud-Installation (max. 5 Minuten)..."
for _ in $(seq 1 60); do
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

OCC="docker exec -u www-data ${INSTANZ_SLUG}-app-1 php occ"

# ---------------------------------------------------------------------------
# 5. Hintergrundjobs auf Cron, Client Push installieren und starten
# ---------------------------------------------------------------------------
echo "### 4. Hintergrundjobs und Client Push"
$OCC background:cron
docker compose ps cron --format '  cron-Container: {{.Status}}'
if $OCC app:list --shipped=false 2>/dev/null | grep -q "notify_push:"; then
  $OCC app:enable notify_push 2>&1 | tail -1
else
  $OCC app:install notify_push 2>&1 | tail -1
fi
docker compose up -d --quiet-pull notify_push
for _ in $(seq 1 30); do
  curl -s -o /dev/null "http://127.0.0.1:${PUSH_LOCAL_PORT}/" && break
  sleep 2
done
docker compose ps notify_push --format '  notify_push-Container: {{.Status}}'

# ---------------------------------------------------------------------------
# 6. Apache-vHost (Port 80; certbot ergaenzt den SSL-vHost + Redirect)
# ---------------------------------------------------------------------------
# Nur beim ersten Lauf schreiben: certbot haengt seinen HTTPS-Redirect an
# diese Datei an, ein erneutes Ueberschreiben wuerde ihn loeschen.
# Die Push-Proxy-Zeilen stehen VOR "ProxyPass /", weil Apache in
# Definitionsreihenfolge matcht.
echo "### 5. Apache-vHost"
if [ -f "$SSL_VHOST_DATEI" ]; then
  echo "  SSL-vHost existiert, Port-80-vHost bleibt unangetastet (certbot-Redirect)"
else
  cat > "$VHOST_DATEI" <<VHOST
<VirtualHost *:80>
    ServerName ${NC_DOMAIN}
    ServerAdmin ${ADMIN_EMAIL}

    ProxyPreserveHost On
    # Client Push (notify_push)
    ProxyPass /push/ws ws://127.0.0.1:${PUSH_LOCAL_PORT}/ws
    ProxyPass /push/ http://127.0.0.1:${PUSH_LOCAL_PORT}/
    ProxyPassReverse /push/ http://127.0.0.1:${PUSH_LOCAL_PORT}/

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
fi

# ---------------------------------------------------------------------------
# 7. Let's-Encrypt-Zertifikat, danach SSL-vHost vervollstaendigen
# ---------------------------------------------------------------------------
echo "### 6. TLS-Zertifikat"
if [ -d "/etc/letsencrypt/live/${NC_DOMAIN}" ]; then
  echo "  Zertifikat existiert schon, certbot renew uebernimmt die Verlaengerung"
else
  certbot --apache -d "${NC_DOMAIN}" --non-interactive --agree-tos -m "${ADMIN_EMAIL}" --redirect
fi

# Im SSL-vHost sicherstellen, was aeltere Instanzen noch nicht haben
# (idempotent: Marker pruefen, Block vor "ProxyPass /" einfuegen).
ssl_vhost_sicherstellen() {  # MARKER, BLOCK (mehrzeilig)
  local marker="$1" block="$2"
  if grep -qF "$marker" "$SSL_VHOST_DATEI"; then
    echo "  SSL-vHost: vorhanden: $marker"
    return 0
  fi
  cp -a "$SSL_VHOST_DATEI" "${SSL_VHOST_DATEI}.vorher-$(date +%Y%m%d-%H%M%S)"
  BLOCK="$block" awk '
    /^[[:space:]]*ProxyPass \/ / && !done { print ENVIRON["BLOCK"]; done=1 }
    { print }
  ' "$SSL_VHOST_DATEI" > "${SSL_VHOST_DATEI}.neu"
  mv "${SSL_VHOST_DATEI}.neu" "$SSL_VHOST_DATEI"
  echo "  SSL-vHost: ergaenzt: $marker"
}
ssl_vhost_sicherstellen "Strict-Transport-Security" "    ${HSTS_HEADER}
"
ssl_vhost_sicherstellen "ProxyPass /push/ws" "    # Client Push (notify_push)
    ProxyPass /push/ws ws://127.0.0.1:${PUSH_LOCAL_PORT}/ws
    ProxyPass /push/ http://127.0.0.1:${PUSH_LOCAL_PORT}/
    ProxyPassReverse /push/ http://127.0.0.1:${PUSH_LOCAL_PORT}/
"
apache2ctl configtest
systemctl reload apache2

# ---------------------------------------------------------------------------
# 8. Client Push an Nextcloud melden und selbst testen
# ---------------------------------------------------------------------------
echo "### 7. Client Push pruefen"
$OCC notify_push:setup "https://${NC_DOMAIN}/push"

echo "=== NEXTCLOUD-SETUP FERTIG ==="
echo "Login: https://${NC_DOMAIN} als ${NC_ADMIN_USER}"
echo "Das Admin-Passwort steht NUR in ${INSTANZ_DIR}/.env (chmod 600, root)."
echo "Naechster Schritt: 03-nextcloud-struktur.sh"
