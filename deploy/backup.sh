#!/usr/bin/env bash
# Nightly SQLite backup. Uses SQLite's online backup, so it is safe while the app is writing.
# Keeps the last 14 copies.
set -euo pipefail
DB=/var/lib/questops/questops.db
OUT=/var/lib/questops/backups
[[ -f "$DB" ]] || exit 0
stamp=$(date -u +%Y%m%d-%H%M%S)
sqlite3 "$DB" ".backup '$OUT/questops-$stamp.db'"
gzip -f "$OUT/questops-$stamp.db"
ls -1t "$OUT"/questops-*.db.gz | tail -n +15 | xargs -r rm --
