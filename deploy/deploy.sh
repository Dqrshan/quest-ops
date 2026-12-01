#!/usr/bin/env bash
# Ship the current working tree to the server, build it there and restart.
#   HOST=ubuntu@1.2.3.4 KEY=~/.ssh/questops-key.pem DOMAIN=questops.example.com deploy/deploy.sh
#   deploy/deploy.sh --setup   # first run: also installs Node, Caddy and the services
# Never copies .env, the local database or node_modules.
set -euo pipefail

HOST="${HOST:?Set HOST, for example HOST=ubuntu@1.2.3.4}"
KEY="${KEY:-$HOME/.ssh/questops-key.pem}"
DOMAIN="${DOMAIN:?Set DOMAIN, for example DOMAIN=questops.example.com}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15)

echo "==> Uploading source to $HOST"
rsync -az --delete -e "${SSH[*]}" \
  --include .env.example --exclude node_modules --exclude .next --exclude data --exclude '.env*' \
  --exclude .git --exclude .hallmark --exclude .impeccable --exclude '*.tsbuildinfo' --exclude next-env.d.ts \
  "$ROOT/" "$HOST:questops-src/"

"${SSH[@]}" "$HOST" "DOMAIN='$DOMAIN' SETUP='${1:-}' bash -s" <<'REMOTE'
set -euo pipefail
sudo mkdir -p /opt/questops
sudo rsync -a --delete --exclude node_modules --exclude .next ~/questops-src/ /opt/questops/
id questops >/dev/null 2>&1 && sudo chown -R questops:questops /opt/questops

if [[ "$SETUP" == "--setup" ]]; then
  sudo DOMAIN="$DOMAIN" bash /opt/questops/deploy/server-setup.sh
  sudo chown -R questops:questops /opt/questops
fi

echo "==> Installing dependencies and building (as the questops user)"
cd /opt/questops
sudo -u questops -H bash -c 'npm ci --no-audit --no-fund --loglevel=error && NEXT_TELEMETRY_DISABLED=1 npm run build 2>&1 | tail -n 25'

echo "==> Restarting"
sudo systemctl restart questops
for i in $(seq 1 30); do
  if curl -fsS -o /dev/null http://127.0.0.1:3000/api/health; then echo "App is up."; break; fi
  sleep 1
done
curl -fsS http://127.0.0.1:3000/api/health
echo
REMOTE
echo "==> Deployed. https://$DOMAIN"
