#!/bin/sh
# Starts the gateway and the servers of local-mcp-servers.yaml, or applies
# a change to them or to .env, waits until it is healthy, and prints where it
# is.
#
# Its host port is GATEWAY_PORT, from the environment or .env, when that is
# set. When it is empty the port is chosen: the one the running gateway
# has, else the one it had last time if that is still free, else the first
# free port from 4000 up. A chosen port is kept in .gateway-port, so the
# gateway keeps its address from one make up to the next.
set -eu
. "$(dirname "$0")/lib.sh"
require_env

STATE=.gateway-port
FIRST_PORT=4000

auth=$(setting GATEWAY_AUTH)
case $(printf '%s' "${auth:-true}" | tr '[:upper:]' '[:lower:]') in
    true | yes | on | 1) auth=on ;;
    false | no | off | 0) auth=off ;;
    *)
        echo "GATEWAY_AUTH is true or false, not $auth" >&2
        exit 1
        ;;
esac

# The MCP servers of local-mcp-servers.yaml, as LiteLLM mcp_servers entries:
# each service with an ai-gateway.mcp.port label, reached by its service
# name on the gateway's network. The gateway gets them in LOCAL_MCP_SERVERS,
# so that a change recreates it.
LOCAL_MCP_SERVERS='{}'
if [ -f "$LOCAL_FILE" ]; then
    local_config=$(docker compose -f "$LOCAL_FILE" config --format json)
    services=$(printf '%s' "$local_config" | jq -c '.services // {}')
    published=$(printf '%s' "$services" |
        jq -r '[to_entries[] | select((.value.ports // []) | length > 0) | .key] | join(", ")')
    if [ -n "$published" ]; then
        echo "The services of $LOCAL_FILE must not publish host ports: remove ports from $published." >&2
        exit 1
    fi
    # Passing on Authorization by its own name would pass on the gateway's
    # key of a caller that authenticates with it; x-mcp-<server>-authorization
    # is the way.
    authorization=$(printf '%s' "$services" | jq -r '
        [to_entries[]
         | select((.value.labels["ai-gateway.mcp.extra_headers"] // "")
                  | ascii_downcase | split(",") | map(gsub("^ +| +$"; "")) | index("authorization"))
         | .key] | join(", ")')
    if [ -n "$authorization" ]; then
        echo "ai-gateway.mcp.extra_headers cannot name Authorization ($authorization): callers send it as x-mcp-<server>-authorization." >&2
        exit 1
    fi
    LOCAL_MCP_SERVERS=$(printf '%s' "$services" | jq -c '
        to_entries
        | map(select(.value.labels["ai-gateway.mcp.port"] != null))
        | map({
            key: (.key | ascii_downcase | gsub("[^a-z0-9_]"; "_")),
            value: ({
                url: "http://\(.key):\(.value.labels["ai-gateway.mcp.port"])\(.value.labels["ai-gateway.mcp.path"] // "/mcp")",
                transport: (.value.labels["ai-gateway.mcp.transport"] // "http"),
                description: "Local MCP server \(.key)",
                auth_type: "none",
                allow_all_keys: true
            } + (
                (.value.labels["ai-gateway.mcp.extra_headers"] // "")
                | split(",") | map(gsub("^ +| +$"; "")) | map(select(. != ""))
                | if length > 0 then {extra_headers: .} else {} end
            ))})
        | from_entries')
fi
export LOCAL_MCP_SERVERS

bind=$(setting GATEWAY_BIND)
bind=${bind:-127.0.0.1}
probe=$bind
[ "$probe" = 0.0.0.0 ] && probe=127.0.0.1

# The port of the gateway that is running now, if any.
running=$(compose_any port litellm 4000 2>/dev/null | sed -n 's/.*://p')

# in_use PORT: whether something other than this gateway listens on PORT.
# curl exits with 7 when nothing accepts the connection.
in_use() {
    [ "$1" = "$running" ] && return 1
    status=0
    curl -s -o /dev/null --max-time 2 "http://$probe:$1/" || status=$?
    [ "$status" -ne 7 ]
}

is_port() {
    case $1 in
        '' | *[!0-9]*) return 1 ;;
    esac
    [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

free_port_from() {
    candidate=$1
    while [ "$candidate" -lt $(($1 + 1000)) ]; do
        if ! in_use "$candidate"; then
            echo "$candidate"
            return 0
        fi
        candidate=$((candidate + 1))
    done
    echo "No free port from $1 to $(($1 + 999)); set GATEWAY_PORT in .env." >&2
    exit 1
}

port=$(setting GATEWAY_PORT)
if [ -n "$port" ]; then
    chosen=false
    if ! is_port "$port"; then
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
    elif is_port "$last" && ! in_use "$last"; then
        port=$last
    else
        port=$(free_port_from "$FIRST_PORT")
    fi
fi

# When Docker cannot publish a chosen port that looked free, the next free
# one is tried. The output is shown and kept, and the exit status of
# compose is kept apart from that of tee.
log=$(temp_file)
result=$(temp_file)
trap 'rm -f "$log" "$result"' EXIT
started=false
attempt=1
while [ "$attempt" -le 5 ]; do
    {
        status=0
        GATEWAY_PORT=$port docker compose up --detach --wait --remove-orphans 2>&1 || status=$?
        echo "$status" > "$result"
    } | tee "$log"
    if [ "$(cat "$result")" -eq 0 ]; then
        started=true
        break
    fi
    if $chosen && grep -qiE "port is already allocated|ports are not available|address already in use" "$log"; then
        echo "Port $port cannot be published; trying another." >&2
        port=$(free_port_from $((port + 1)))
        attempt=$((attempt + 1))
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
if [ "$auth" = on ]; then
    echo "Authentication is on: callers send a key from make key, or the master key."
else
    echo "Authentication is off for the models and MCP servers (GATEWAY_AUTH=false): any caller"
    echo "that reaches $bind:$port can use them. The admin API and UI take the master key."
fi
echo "  API (OpenAI, Anthropic)  $url/v1"
echo "  MCP servers              $url/<server>/mcp, all of them at $url/mcp"
echo "  Admin UI                 $url/ui  (user admin, password: make master-key)"
for server in $(printf '%s' "$LOCAL_MCP_SERVERS" | jq -r 'keys[]'); do
    echo "  Local MCP server         $url/$server/mcp"
done
