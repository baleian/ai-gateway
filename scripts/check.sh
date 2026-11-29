#!/bin/sh
# Checks a running gateway the way its clients use it: its health, its
# models, and the tools of each MCP server over Streamable HTTP.
#
# HEADERS adds request headers to the MCP requests, separated by ";", such
# as HEADERS='x-mcp-github-authorization: Bearer <token>'.
set -u
. "$(dirname "$0")/lib.sh"
require_env

url=$(./scripts/url.sh) || exit 1
failed=0

# The master key, and the HEADERS, go to curl in a config file.
config=$(temp_file)
headers=$(temp_file)
trap 'rm -f "$config" "$headers"' EXIT
curl_config "$config"
printf '%s\n' "${HEADERS:-}" | tr ';' '\n' | sed 's/^ *//; s/ *$//; /^$/d; s/\\/\\\\/g; s/"/\\"/g' |
    while IFS= read -r header; do
        printf 'header = "%s"\n' "$header"
    done > "$headers"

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
models=$(curl -fsS -m 30 -K "$config" "$url/v1/models" | jq -r '.data[].id')
if [ -z "$models" ]; then
    warn "none (add them to config/litellm.yaml)"
else
    for model in $models; do ok "$model"; done
fi

echo "MCP servers"
# mcp SERVER SESSION BODY [CURL ARGS...]
mcp() {
    server=$1 session=$2 body=$3
    shift 3
    [ -n "$session" ] && set -- -H "mcp-session-id: $session" "$@"
    curl -sS -m 30 -X POST "$url/$server/mcp" -K "$config" -K "$headers" \
        -H 'Content-Type: application/json' \
        -H 'Accept: application/json, text/event-stream' \
        -H 'MCP-Protocol-Version: 2025-06-18' \
        "$@" --data "$body"
}
servers=$(curl -fsS -m 30 -K "$config" "$url/v1/mcp/server" | jq -r '.[] | .alias // .server_name')
[ -z "$servers" ] && warn "none (add them to config/litellm.yaml or $LOCAL_FILE)"
for server in $servers; do
    dump=$(temp_file)
    mcp "$server" "" '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"ai-gateway-check","version":"1"}}}' \
        -D "$dump" -o /dev/null
    session=$(tr -d '\r' < "$dump" | awk -F': ' 'tolower($1) == "mcp-session-id" {print $2}')
    rm -f "$dump"
    mcp "$server" "$session" '{"jsonrpc":"2.0","method":"notifications/initialized"}' -o /dev/null
    reply=$(mcp "$server" "$session" '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' |
        sed -n 's/^data: //p; /^{/p' | tail -n 1)
    count=$(printf '%s' "$reply" | jq -r '.result.tools | length' 2>/dev/null)
    case $count in
        '' | null | 0 | *[!0-9]*)
            message=$(printf '%s' "$reply" | jq -r '.error.message // empty' 2>/dev/null)
            warn "$server: no tools${message:+: $message} (does it need headers? HEADERS=...)"
            ;;
        *) ok "$server: $count tools" ;;
    esac
done

exit $failed
