#!/usr/bin/env bash
# Consistent snapshot of the notes directory and the SQLite database.
#
#   ./backup.sh [output-dir]          # default ./backups
#
# Notes are plain markdown, so a tar is enough. The database holds derived state
# (entities, observations, relations, search index) and must be copied with
# VACUUM INTO rather than cp: copying a live WAL database gives a torn file.
set -euo pipefail

COMPOSE_FILE="${COMPOSE_FILE:-deploy/team/compose.yaml}"
OUT="${1:-./backups}"
NOTES_DIR="${BASIC_MEMORY_NOTES_DIR:-./team-notes}"
STAMP="$(date +%Y%m%d-%H%M%S)"

mkdir -p "$OUT"

# 1. Consistent DB snapshot inside the container, then copy it out.
docker compose -f "$COMPOSE_FILE" exec -T basic-memory python - <<'PY'
import sqlite3

con = sqlite3.connect("/data/state/memory.db")
con.execute("VACUUM INTO '/data/state/memory-snapshot.db'")
con.close()
PY
docker compose -f "$COMPOSE_FILE" cp basic-memory:/data/state/memory-snapshot.db "$OUT/memory-$STAMP.db"
docker compose -f "$COMPOSE_FILE" exec -T basic-memory rm -f /data/state/memory-snapshot.db

# 2. Canonical notes.
if [ -d "$NOTES_DIR" ]; then
	tar -czf "$OUT/notes-$STAMP.tar.gz" -C "$(dirname "$NOTES_DIR")" "$(basename "$NOTES_DIR")"
else
	echo "warning: notes dir '$NOTES_DIR' not found; skipped" >&2
fi

echo "wrote:"
ls -lh "$OUT"/*"$STAMP"*
