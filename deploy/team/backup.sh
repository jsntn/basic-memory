#!/usr/bin/env bash
# Consistent snapshot of the notes directory and the SQLite database.
#
#   ./backup.sh [output-dir]          # default ./backups
#
# Notes are plain markdown, so a tar is enough. The database holds derived state
# (entities, observations, relations, search index) and must be copied with
# VACUUM INTO rather than cp: copying a live WAL database gives a torn file.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="${COMPOSE_FILE:-$SCRIPT_DIR/compose.yaml}"
OUT="${1:-./backups}"
STAMP="$(date +%Y%m%d-%H%M%S)"

# Compose reads .env and resolves relative bind mounts against the compose file's
# directory. Mirror both rules: a CWD-relative default backs up nothing when this
# script is run from the repository root, which is how the README invokes it.
PROJECT_DIR="$(dirname "$COMPOSE_FILE")"
ENV_FILE="${ENV_FILE:-$PROJECT_DIR/.env}"
if [ -f "$ENV_FILE" ]; then
	set -a
	# shellcheck disable=SC1090
	. "$ENV_FILE"
	set +a
fi
NOTES_DIR="${BASIC_MEMORY_NOTES_DIR:-./team-notes}"
case "$NOTES_DIR" in
	/*) ;;
	*) NOTES_DIR="$PROJECT_DIR/$NOTES_DIR" ;;
esac

mkdir -p "$OUT"

# 1. Consistent DB snapshot inside the container, then copy it out.
docker compose -f "$COMPOSE_FILE" exec -T basic-memory python - <<'PY'
import os
import sqlite3

snapshot = "/data/state/memory-snapshot.db"
# VACUUM INTO refuses to overwrite; a failed earlier run can leave this behind.
if os.path.exists(snapshot):
    os.remove(snapshot)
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
