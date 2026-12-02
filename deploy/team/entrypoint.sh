#!/bin/sh
# Register the shared project once, then run the MCP server.
# POSIX sh: the runtime image has no bash guarantee under a slim base.
set -eu

PROJECT="${BASIC_MEMORY_TEAM_PROJECT:-team}"
NOTES="${BASIC_MEMORY_TEAM_NOTES:-/data/notes}"
PORT="${BASIC_MEMORY_MCP_PORT:-8000}"

# Trigger: bind address is 0.0.0.0 inside the container, where the token is the
# only gate between a mapped port and every write tool.
# Why: a short or empty secret is worse than a missing one because it looks safe.
# Outcome: refuse to start instead of serving an easily guessed endpoint.
# Exception: BASIC_MEMORY_ALLOW_NO_TOKEN=1 is for deployments where a reverse
# proxy authenticates every caller (per-user credentials at the edge).
if [ -z "${BASIC_MEMORY_MCP_AUTH_TOKEN:-}" ]; then
    if [ "${BASIC_MEMORY_ALLOW_NO_TOKEN:-0}" != "1" ]; then
        echo "refusing to start: BASIC_MEMORY_MCP_AUTH_TOKEN is required" >&2
        echo "set it, or set BASIC_MEMORY_ALLOW_NO_TOKEN=1 behind an authenticating proxy" >&2
        exit 1
    fi
    echo "warning: no bearer token; relying on the reverse proxy for authentication" >&2
elif [ "${#BASIC_MEMORY_MCP_AUTH_TOKEN}" -lt 16 ]; then
    echo "refusing to start: BASIC_MEMORY_MCP_AUTH_TOKEN must be at least 16 characters" >&2
    exit 1
fi

mkdir -p "$NOTES"

# Idempotent registration: `project add` refuses an existing project, and the
# config volume now has to survive restarts and rolling upgrades.
if ! basic-memory project info "$PROJECT" --json --local >/dev/null 2>&1; then
    echo "registering project '$PROJECT' at $NOTES"
    # --no-wait: the MCP server's startup recovery indexes the existing files in
    # the background; blocking here would delay the first healthy response.
    basic-memory project add "$PROJECT" "$NOTES" --no-wait --local
fi

echo "starting MCP server (project=$PROJECT, port=$PORT, auth=on)"
exec basic-memory mcp \
    --transport streamable-http \
    --host 0.0.0.0 \
    --port "$PORT" \
    --path /mcp \
    --project "$PROJECT"
