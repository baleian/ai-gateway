#!/usr/bin/env bash
# Starts the gateway and the servers of local-mcp-servers.yaml, or applies
# a change to them or to .env, waits until it is healthy, and prints where it
# is.
#
# Its host port is GATEWAY_PORT, from the environment or .env, when that is
# set. When it is empty the port is chosen: the one the running gateway
# has, else the one it had last time if that is still free, else the first
# free port from 4000 up. A chosen port is kept in .gateway-port, so the
# gateway keeps its address from one make up to the next.
set -euo pipefail

cd "$(dirname "$0")/.."

STATE=.gateway-port
FIRST_PORT=4000
LOCAL_FILE=local-mcp-servers.yaml

# make sets it; the same files when run by hand.
if [ -z "${COMPOSE_FILE:-}" ]; then
    COMPOSE_FILE=compose.yaml
    [ -f "$LOCAL_FILE" ] && COMPOSE_FILE="$COMPOSE_FILE:$LOCAL_FILE"
    export COMPOSE_FILE
fi

# The value of a setting: the environment's when it is set there, as
# Compose does, else the last one in .env, without quotes.
setting() {
    local name=$1
    if [ -n "${!name+set}" ]; then
        printf '%s' "${!name}"
    else
        sed -n "s/^$name=//p" .env | tail -n 1 | sed "s/^[\"']//; s/[\"']\$//"
    fi
}

# The MCP servers of local-mcp-servers.yaml, as LiteLLM mcp_servers entries:
# each service with an ai-gateway.mcp.port label, reached by its service
# name on the gateway's network. The gateway gets them in LOCAL_MCP_SERVERS,
# so that a change recreates it.
LOCAL_MCP_SERVERS='{}'
if [ -f "$LOCAL_FILE" ]; then
    services=$(docker compose -f "$LOCAL_FILE" config --format json | jq -c '.services // {}')
    published=$(jq -r '[to_entries[] | select((.value.ports // []) | length > 0) | .key] | join(", ")' <<<"$services")
    if [ -n "$published" ]; then
        echo "The services of $LOCAL_FILE must not publish host ports: remove ports from $published." >&2
        exit 1
    fi
    LOCAL_MCP_SERVERS=$(jq -c '
        to_entries
        | map(select(.value.labels["ai-gateway.mcp.port"] != null))
        | map({
            key: (.key | ascii_downcase | gsub("[^a-z0-9_]"; "_")),
            value: {
                url: "http://\(.key):\(.value.labels["ai-gateway.mcp.port"])\(.value.labels["ai-gateway.mcp.path"] // "/mcp")",
                transport: (.value.labels["ai-gateway.mcp.transport"] // "http"),
                description: "Local MCP server \(.key)",
                auth_type: "none",
                allow_all_keys: true
            }})
        | from_entries' <<<"$services")
fi
export LOCAL_MCP_SERVERS

bind=$(setting GATEWAY_BIND)
bind=${bind:-127.0.0.1}
probe=$bind
[ "$probe" = 0.0.0.0 ] && probe=127.0.0.1

# The port of the gateway that is running now, if any.
running=$(docker compose port litellm 4000 2>/dev/null | sed -n 's/.*://p' || true)

# Whether something other than this gateway listens on a port.
in_use() {
    [ "$1" != "$running" ] && timeout 1 bash -c "exec 3<>/dev/tcp/$probe/$1" 2>/dev/null
}

free_port_from() {
    local port
    for ((port = $1; port < $1 + 1000; port++)); do
        in_use "$port" || { echo "$port"; return; }
    done
    echo "No free port from $1 to $(($1 + 999)); set GATEWAY_PORT in .env." >&2
    exit 1
}

port=$(setting GATEWAY_PORT)
if [ -n "$port" ]; then
    chosen=false
    if ! [[ $port =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
        echo "GATEWAY_PORT is not a port: $port" >&2
        exit 1
    fi
    if in_use "$port"; then
        echo "Port $port (GATEWAY_PORT) is in use by another program: free it, set another" >&2
        echo "GATEWAY_PORT in .env, or leave it empty to have a free port chosen." >&2
        exit 1
    fi
else
    chosen=true
    last=$(cat "$STATE" 2>/dev/null || true)
    if [ -n "$running" ]; then
        port=$running
    elif [[ $last =~ ^[0-9]+$ ]] && ! in_use "$last"; then
        port=$last
    else
        port=$(free_port_from "$FIRST_PORT")
    fi
fi

# When Docker cannot publish a chosen port that looked free, the next free
# one is tried.
log=$(mktemp)
trap 'rm -f "$log"' EXIT
started=false
for attempt in 1 2 3 4 5; do
    if GATEWAY_PORT=$port docker compose up --detach --wait --remove-orphans 2>&1 | tee "$log"; then
        started=true
        break
    fi
    if $chosen && grep -qiE "port is already allocated|ports are not available|address already in use" "$log"; then
        echo "Port $port cannot be published; trying another." >&2
        port=$(free_port_from $((port + 1)))
        continue
    fi
    exit 1
done
$started || exit 1

if $chosen; then
    echo "$port" > "$STATE"
    how="chosen because GATEWAY_PORT is empty; set it in .env to fix the port"
else
    how="GATEWAY_PORT"
fi
url="http://localhost:$port"
echo
echo "The gateway listens on $bind:$port ($how)."
echo "  API (OpenAI, Anthropic)  $url/v1"
echo "  MCP servers              $url/<server>/mcp, all of them at $url/mcp"
echo "  Admin UI                 $url/ui  (user admin, password: make master-key)"
for server in $(jq -r 'keys[]' <<<"$LOCAL_MCP_SERVERS"); do
    echo "  Local MCP server         $url/$server/mcp"
done
