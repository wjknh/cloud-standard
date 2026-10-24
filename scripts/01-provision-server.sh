#!/usr/bin/env bash
# ============================================================================
# 01-provision-server.sh - Server-Grundprovisionierung (WJ-Kreis-Digital-Standard)
# ============================================================================
# Zielsystem: Ubuntu 26.04 LTS (Cloud-Image, z. B. Hetzner). Erste Ausfuehrung
# als root. Jede Aktion ist idempotent: das Script darf beliebig oft laufen.
#
# Faktengrundlage und Quellen-URLs: meta/recherche-ubuntu-2604.md
# (Docker-Repo: https://docs.docker.com/engine/install/ubuntu/ ,
#  certbot-Snap: https://certbot.eff.org/instructions?ws=apache&os=snap ,
#  ufw-Reihenfolge: DigitalOcean/Hetzner Initial-Server-Setup-Guides,
#  unattended-upgrades: https://ubuntu.com/server/docs/how-to/software/automatic-updates/ )
#
# Schritte:
#   1. System aktualisieren, Journal auf 1 GB begrenzen
#   2. Non-Root-Admin-User sicherstellen (sudo-Gruppe, SSH-Key)
#   3. unattended-upgrades pruefen (auf Ubuntu Server per Default aktiv)
#   4. Firewall ufw: SSH ZUERST erlauben, dann aktivieren, dann 80/443
#   5. Apache + Reverse-Proxy-Module, HTTP/2, mpm_event-Pruefung
#   6. Docker aus dem offiziellen apt-Repo (deb822-Format)
#   7. certbot als Snap
#   8. NUR mit Flag --ssh-haerten: PasswordAuthentication no, PermitRootLogin no
#
# SSH-Haertung ist bewusst hinter ein Flag gelegt (Lockout-Vermeidung):
# erst den Login als Admin-User in einem ZWEITEN Terminal testen, erst danach
# das Script erneut mit --ssh-haerten laufen lassen.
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
  echo "  Dann eure Werte eintragen (Schema: meta/variablen-schema.md)." >&2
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
    echo "Bitte in $KONF setzen. Schema und Validierung: meta/variablen-schema.md" >&2
    exit 1
  fi
}
brauche KREIS_NAME SSH_USER NC_DOMAIN

SSH_HAERTEN="nein"
[ "${1:-}" = "--ssh-haerten" ] && SSH_HAERTEN="ja"

if [ "$(id -u)" -ne 0 ]; then
  echo "FEHLER: Bitte als root ausfuehren (Erstprovisionierung)." >&2
  exit 1
fi

echo "=== Grundprovisionierung fuer ${KREIS_NAME} ==="

# ---------------------------------------------------------------------------
# 1. System aktualisieren
# ---------------------------------------------------------------------------
echo "### 1. System aktualisieren"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get upgrade -y -q
# Journal begrenzen: ungedeckelt waechst es auf kleinen Platten in den
# Gigabyte-Bereich (Referenz: 2,7 GB bei 88 % Plattenbelegung).
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=1G\n' > /etc/systemd/journald.conf.d/50-wjd-groesse.conf
systemctl restart systemd-journald
echo "  Journal auf 1 GB begrenzt"

# ---------------------------------------------------------------------------
# 2. Non-Root-Admin-User (SSH_USER) sicherstellen
# ---------------------------------------------------------------------------
echo "### 2. Admin-User ${SSH_USER}"
if id "$SSH_USER" >/dev/null 2>&1; then
  echo "  User existiert schon"
else
  adduser --disabled-password --gecos "" "$SSH_USER"
  echo "  User angelegt (ohne Passwort, Login nur per SSH-Key)"
fi
if id -nG "$SSH_USER" | tr ' ' '\n' | grep -qx sudo; then
  echo "  sudo-Gruppe: schon Mitglied"
else
  usermod -aG sudo "$SSH_USER"
  echo "  sudo-Gruppe: hinzugefuegt"
fi
# SSH-Key von root uebernehmen, falls der User noch keinen hat
# (Hetzner-Cloud-Image legt den Key beim Provisionieren bei root ab).
USER_HOME="$(getent passwd "$SSH_USER" | cut -d: -f6)"
if [ ! -s "$USER_HOME/.ssh/authorized_keys" ] && [ -s /root/.ssh/authorized_keys ]; then
  mkdir -p "$USER_HOME/.ssh"
  cp /root/.ssh/authorized_keys "$USER_HOME/.ssh/authorized_keys"
  chown -R "$SSH_USER":"$SSH_USER" "$USER_HOME/.ssh"
  chmod 700 "$USER_HOME/.ssh"
  chmod 600 "$USER_HOME/.ssh/authorized_keys"
  echo "  authorized_keys von root uebernommen"
else
  echo "  authorized_keys vorhanden oder keine root-Keys zum Uebernehmen"
fi

# ---------------------------------------------------------------------------
# 3. unattended-upgrades pruefen (nur verifizieren, Default ist aktiv)
# ---------------------------------------------------------------------------
echo "### 3. unattended-upgrades"
if dpkg -s unattended-upgrades >/dev/null 2>&1; then
  echo "  Paket installiert (Ubuntu-Server-Default)"
else
  apt-get install -y -q unattended-upgrades
  echo "  Paket nachinstalliert"
fi
echo "  Konfiguration: /etc/apt/apt.conf.d/20auto-upgrades und 50unattended-upgrades"
grep -h "Unattended-Upgrade" /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null || true

# ---------------------------------------------------------------------------
# 4. Firewall ufw: SSH ZUERST, dann aktivieren, dann 80/443
# ---------------------------------------------------------------------------
echo "### 4. Firewall ufw"
apt-get install -y -q ufw
ufw allow OpenSSH >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
if ufw status | grep -q "Status: active"; then
  echo "  ufw schon aktiv"
else
  ufw --force enable
  echo "  ufw aktiviert (OpenSSH, 80, 443)"
fi
echo "  WICHTIG: Docker publiziert Container-Ports per iptables AN ufw VORBEI."
echo "  Deshalb binden alle Compose-Dateien des Standards Ports nur an 127.0.0.1"
echo "  und exponieren Dienste ueber den Apache-Reverse-Proxy."

# ---------------------------------------------------------------------------
# 5. Apache + Reverse-Proxy-Module
# ---------------------------------------------------------------------------
echo "### 5. Apache"
apt-get install -y -q apache2
# proxy/proxy_http: Reverse Proxy auf HTTP-Backends (Nextcloud-Container)
# proxy_wstunnel: WebSocket-Backends (n8n, Talk-HPB), headers: X-Forwarded-*
# ssl/rewrite: TLS-vHosts und Redirects (certbot nutzt beide)
# http2: HTTP/2 fuer alle TLS-vHosts (braucht mpm_event, siehe unten)
a2enmod -q proxy proxy_http proxy_wstunnel headers ssl rewrite http2 >/dev/null
# Weg A braucht kein PHP auf dem Host. Ohne mod_php laeuft Apache mit
# mpm_event (Threads, deutlich sparsamer als prefork, Voraussetzung fuer HTTP/2).
if [ "$(a2query -M)" != "event" ]; then
  echo "  WARNUNG: Apache-MPM ist $(a2query -M), nicht event. Ist mod_php installiert?"
fi
cat > /etc/apache2/conf-available/wjd-basis.conf <<APACHECONF
# WJ-Kreis-Digital-Standard: Apache-Grundeinstellungen (01-provision-server.sh)
Protocols h2 http/1.1
ServerName ${NC_DOMAIN}
ServerTokens Prod
ServerSignature Off
APACHECONF
a2enconf -q wjd-basis
apache2ctl configtest
systemctl reload apache2
echo "  Apache laeuft (MPM $(a2query -M)), Module aktiv, HTTP/2 an"

# ---------------------------------------------------------------------------
# 6. Docker aus dem offiziellen apt-Repo (nicht docker.io, kein Convenience-Script)
# ---------------------------------------------------------------------------
echo "### 6. Docker"
apt-get install -y -q ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
if [ ! -f /etc/apt/keyrings/docker.asc ]; then
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "  GPG-Key abgelegt"
fi
if [ ! -f /etc/apt/sources.list.d/docker.sources ]; then
  UBUNTU_CODENAME="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
  cat > /etc/apt/sources.list.d/docker.sources <<REPO
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME}
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
REPO
  apt-get update -q
  echo "  Repo eingetragen (deb822, Suite ${UBUNTU_CODENAME})"
fi
apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
# Sicherheitshinweis: Mitgliedschaft in der docker-Gruppe ist root-aequivalent.
# NUR der Admin-User kommt hinein, niemand sonst.
if id -nG "$SSH_USER" | tr ' ' '\n' | grep -qx docker; then
  echo "  ${SSH_USER} schon in Gruppe docker"
else
  usermod -aG docker "$SSH_USER"
  echo "  ${SSH_USER} in Gruppe docker aufgenommen (neu einloggen noetig)"
fi
docker --version

# ---------------------------------------------------------------------------
# 7. certbot als Snap (Projekt-Empfehlung)
# ---------------------------------------------------------------------------
echo "### 7. certbot"
if dpkg -s certbot >/dev/null 2>&1; then
  apt-get remove -y -q certbot
  echo "  apt-Version von certbot entfernt (Konfliktvermeidung)"
fi
if ! command -v certbot >/dev/null 2>&1; then
  snap install --classic certbot
  ln -sf /snap/bin/certbot /usr/local/bin/certbot
  echo "  certbot als Snap installiert"
else
  echo "  certbot vorhanden: $(certbot --version 2>&1)"
fi
certbot renew --dry-run >/dev/null 2>&1 && echo "  Auto-Renewal ok (dry-run)" \
  || echo "  Auto-Renewal-dry-run noch ohne Zertifikate, spaeter erneut pruefen"

# ---------------------------------------------------------------------------
# 8. SSH-Haertung (nur mit --ssh-haerten)
# ---------------------------------------------------------------------------
echo "### 8. SSH-Haertung"
DROPIN=/etc/ssh/sshd_config.d/60-wjd-haerten.conf
if [ "$SSH_HAERTEN" = "ja" ]; then
  if [ ! -s "$USER_HOME/.ssh/authorized_keys" ]; then
    echo "FEHLER: ${SSH_USER} hat keine authorized_keys. Haertung wuerde euch aussperren." >&2
    exit 1
  fi
  cat > "$DROPIN" <<'HAERTEN'
# WJ-Kreis-Digital-Standard: SSH-Haertung (Key-only, kein Root-Login)
PasswordAuthentication no
PermitRootLogin no
HAERTEN
  sshd -t
  # Hinweis: sshd laeuft seit Ubuntu 22.10 per systemd-Socket-Aktivierung;
  # bei Port-Aenderungen zusaetzlich ssh.socket beachten (siehe Recherche-Dossier).
  systemctl restart ssh
  echo "  Haertung aktiv: $DROPIN"
else
  echo "  UEBERSPRUNGEN. So geht ihr vor:"
  echo "  1. In einem ZWEITEN Terminal testen: ssh ${SSH_USER}@<SERVER_IP> && sudo -v"
  echo "  2. Erst wenn das klappt: $0 --ssh-haerten"
fi

echo "=== PROVISIONIERUNG FERTIG ==="
echo "Naechster Schritt: DNS-A-Record setzen, dann 02-nextcloud-docker.sh"
