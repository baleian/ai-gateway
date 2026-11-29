#!/usr/bin/env bash
# Checks a running gateway the way its clients use it: its health, its
# models, and the tools of each MCP server over Streamable HTTP.
#
# HEADERS adds request headers to the MCP requests, separated by ";", such
# as HEADERS='x-mcp-github-authorization: Bearer <token>'.
set -uo pipefail

cd "$(dirname "$0")/.."

key=$(sed -n 's/^LITELLM_MASTER_KEY=//p' .env | tail -n 1)
url=$(./scripts/url.sh) || exit 1
failed=0

ok() { printf '  \033[32mok\033[0m    %s\n' "$*"; }
bad() { printf '  \033[31mfail\033[0m  %s\n' "$*"; failed=1; }
warn() { printf '  \033[33mwarn\033[0m  %s\n' "$*"; }

echo "Gateway $url"
if curl -fsS -m 5 "$url/health/liveliness" >/dev/null 2>&1; then
    ok "liveliness"
else
    bad "liveliness: the gateway does not answer (make logs)"
    exit 1
fi
db=$(curl -fsS -m 10 "$url/health/readiness" | jq -r '.db // "unknown"')
if [ "$db" = "connected" ]; then ok "database $db"; else bad "database $db"; fi

echo "Models"
models=$(curl -fsS -m 30 -H "Authorization: Bearer $key" "$url/v1/models" | jq -r '.data[].id')
if [ -z "$models" ]; then
    warn "none (add them to config/litellm.yaml)"
else
    for model in $models; do ok "$model"; done
fi

echo "MCP servers"
extra=()
IFS=';' read -ra pairs <<<"${HEADERS:-}"
for header in "${pairs[@]}"; do
    header=$(sed 's/^ *//; s/ *$//' <<<"$header")
    [ -n "$header" ] && extra+=(-H "$header")
done
mcp() {
    local server=$1 session=$2 body=$3
    shift 3
    curl -sS -m 30 -X POST "$url/$server/mcp" \
        -H "Authorization: Bearer $key" \
        -H 'Content-Type: application/json' \
        -H 'Accept: application/json, text/event-stream' \
        -H 'MCP-Protocol-Version: 2025-06-18' \
        ${session:+-H "mcp-session-id: $session"} \
        "${extra[@]}" "$@" --data "$body"
}
servers=$(curl -fsS -m 30 -H "Authorization: Bearer $key" "$url/v1/mcp/server" | jq -r '.[] | .alias // .server_name')
[ -z "$servers" ] && warn "none (add them to config/litellm.yaml or local-mcp-servers.yaml)"
for server in $servers; do
    headers=$(mktemp)
    mcp "$server" "" '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"ai-gateway-check","version":"1"}}}' \
        -D "$headers" -o /dev/null
    session=$(tr -d '\r' < "$headers" | awk -F': ' 'tolower($1) == "mcp-session-id" {print $2}')
    rm -f "$headers"
    mcp "$server" "$session" '{"jsonrpc":"2.0","method":"notifications/initialized"}' -o /dev/null
    reply=$(mcp "$server" "$session" '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' |
        sed -n 's/^data: //p; /^{/p' | tail -n 1)
    count=$(jq -r '.result.tools | length' <<<"$reply" 2>/dev/null)
    if [ -n "$count" ] && [ "$count" != "null" ] && [ "$count" -gt 0 ]; then
        ok "$server: $count tools"
    else
        message=$(jq -r '.error.message // empty' <<<"$reply" 2>/dev/null)
        warn "$server: no tools${message:+: $message} (does it need headers? HEADERS=...)"
    fi
done

exit $failed
