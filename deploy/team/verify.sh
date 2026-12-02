#!/usr/bin/env bash
# Smoke-test the auth gate and the MCP handshake.
#
#   export BASIC_MEMORY_MCP_AUTH_TOKEN='<the same token>'
#   ./verify.sh                       # http://127.0.0.1:8000/mcp
#   ./verify.sh https://memory.example.com/mcp
set -uo pipefail

URL="${1:-http://127.0.0.1:8000/mcp}"
TOKEN="${BASIC_MEMORY_MCP_AUTH_TOKEN:?export BASIC_MEMORY_MCP_AUTH_TOKEN first}"

payload='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"verify","version":"1"}}}'

request() {
	curl -sS -o /dev/null -w '%{http_code}' -m 10 \
		-X POST "$URL" \
		-H 'Content-Type: application/json' \
		-H 'Accept: application/json, text/event-stream' \
		"$@" -d "$payload"
}

no_token=$(request)
wrong_token=$(request -H 'Authorization: Bearer definitely-not-the-token')
right_token=$(request -H "Authorization: Bearer $TOKEN")

printf 'no token     -> %s (want 401)\n' "$no_token"
printf 'wrong token  -> %s (want 401)\n' "$wrong_token"
printf 'right token  -> %s (want 200)\n' "$right_token"

if [ "$no_token" = "401" ] && [ "$wrong_token" = "401" ] && [ "$right_token" = "200" ]; then
	echo "OK: endpoint is reachable and gated"
	exit 0
fi
echo "FAILED: check the token, the URL, and that the container is healthy" >&2
exit 1
