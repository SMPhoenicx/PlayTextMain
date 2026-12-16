#!/usr/bin/env bash
# Builds, tests and ships the server, then restarts it. Run from your Mac:
#   server/deploy/deploy.sh
# Set TARGET to deploy somewhere else (default deploy@live.1612125.xyz).
set -euo pipefail
TARGET="${TARGET:-deploy@live.1612125.xyz}"
cd "$(dirname "$0")/.."

npm ci
npm test

rsync -az --delete dist package.json package-lock.json "$TARGET:/opt/playtext-live/"
ssh "$TARGET" 'set -e
  cd /opt/playtext-live
  npm ci --omit=dev --no-audit --no-fund
  sudo systemctl restart playtext-live
  sleep 1
  curl -fsS http://127.0.0.1:8787/health; echo'

echo "Deployed. Public check: curl https://live.1612125.xyz/health"
