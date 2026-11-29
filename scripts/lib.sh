# Shared by the scripts, which source it. POSIX sh and tools only, so that
# they run on BSD and macOS as on Linux.

cd "$(dirname "$0")/.." || exit 1

LOCAL_FILE=local-mcp-servers.yaml

# Every compose command covers the gateway and the local MCP servers.
if [ -z "${COMPOSE_FILE:-}" ]; then
    COMPOSE_FILE=compose.yaml
    [ -f "$LOCAL_FILE" ] && COMPOSE_FILE="$COMPOSE_FILE:$LOCAL_FILE"
fi
export COMPOSE_FILE

# setting NAME prints a setting: the environment's value when it is set
# there, as Compose reads it, else the last one in .env, without quotes.
setting() {
    if eval "[ -n \"\${$1+set}\" ]"; then
        eval "printf '%s' \"\$$1\""
    elif [ -f .env ]; then
        sed -n "s/^$1=//p" .env | tail -n 1 | sed "s/^[\"']//; s/[\"']\$//"
    fi
}

require_env() {
    if [ ! -f .env ]; then
        echo "There is no .env: run make install first." >&2
        exit 1
    fi
}

# Compose wants the gateway's secrets to read compose.yaml. Pulling, and the
# commands on containers that exist, do not use them, so these run without.
compose_any() {
    LITELLM_MASTER_KEY=- LITELLM_SALT_KEY=- POSTGRES_PASSWORD=- docker compose "$@"
}

temp_file() {
    mktemp "${TMPDIR:-/tmp}/ai-gateway.XXXXXX"
}

# curl_config FILE writes a curl config that sends the master key, so that
# the key is not on a command line.
curl_config() {
    printf 'header = "Authorization: Bearer %s"\n' "$(setting LITELLM_MASTER_KEY)" > "$1"
}
