#!/usr/bin/env bash
# One-time (and re-runnable) setup for a fresh Ubuntu 24.04 server.
# Installs Node 24, Caddy and the QuestOps service. Run as root:
#   sudo DOMAIN=questops.example.com bash deploy/server-setup.sh
set -euo pipefail

DOMAIN="${DOMAIN:?Set DOMAIN, for example DOMAIN=questops.example.com}"
APP_DIR=/opt/questops
DATA_DIR=/var/lib/questops
ENV_FILE=/etc/questops.env

export DEBIAN_FRONTEND=noninteractive

echo "==> Swap (2 GB), so next build has room on small instances"
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null
  swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "==> Base packages"
apt-get update -qq
apt-get install -y -qq ca-certificates curl gnupg build-essential python3 sqlite3 rsync debian-keyring debian-archive-keyring apt-transport-https unattended-upgrades >/dev/null

echo "==> Node.js 24"
if ! command -v node >/dev/null || [[ "$(node -v)" != v24* ]]; then
  curl -fsSL https://deb.nodesource.com/setup_24.x | bash - >/dev/null
  apt-get install -y -qq nodejs >/dev/null
fi
node -v

echo "==> Caddy"
if ! command -v caddy >/dev/null; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -qq
  apt-get install -y -qq caddy >/dev/null
fi

echo "==> Service user and directories"
id questops >/dev/null 2>&1 || useradd --system --home "$APP_DIR" --shell /usr/sbin/nologin questops
mkdir -p "$APP_DIR" "$DATA_DIR/backups"
chown -R questops:questops "$APP_DIR" "$DATA_DIR"
chmod 750 "$DATA_DIR"

echo "==> Environment file (secrets are added separately, never committed)"
if [[ ! -f "$ENV_FILE" ]]; then
  install -m 640 -o root -g questops /dev/null "$ENV_FILE"
fi
set_env() { # set_env KEY VALUE, replacing an existing line
  if grep -q "^$1=" "$ENV_FILE"; then sed -i "s|^$1=.*|$1=$2|" "$ENV_FILE"; else echo "$1=$2" >> "$ENV_FILE"; fi
}
set_env NODE_ENV production
set_env HOSTNAME 127.0.0.1
set_env PORT 3000
set_env QUESTOPS_DB "$DATA_DIR/questops.db"
set_env PUBLIC_ORIGIN "https://$DOMAIN"
set_env NEXT_TELEMETRY_DISABLED 1

echo "==> systemd units"
install -m 644 "$APP_DIR/deploy/questops.service" /etc/systemd/system/questops.service
install -m 644 "$APP_DIR/deploy/questops-backup.service" /etc/systemd/system/questops-backup.service
install -m 644 "$APP_DIR/deploy/questops-backup.timer" /etc/systemd/system/questops-backup.timer
install -m 755 "$APP_DIR/deploy/backup.sh" /usr/local/bin/questops-backup
systemctl daemon-reload
systemctl enable questops.service questops-backup.timer >/dev/null
systemctl start questops-backup.timer

echo "==> Caddy site for $DOMAIN"
sed "s|{\$DOMAIN}|$DOMAIN|g" "$APP_DIR/deploy/Caddyfile" > /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null
# validate runs as root and may create the log file; the service runs as caddy and must own it.
mkdir -p /var/log/caddy && chown -R caddy:caddy /var/log/caddy
systemctl enable caddy >/dev/null
systemctl reload caddy || systemctl restart caddy

echo "==> Automatic security updates"
dpkg-reconfigure -f noninteractive unattended-upgrades >/dev/null

echo "Setup done. Next: deploy/deploy.sh builds and starts the app."
