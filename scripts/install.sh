#!/bin/sh
# Checks the tools, writes .env with new secrets, and pulls the images.
set -eu
. "$(dirname "$0")/lib.sh"

for tool in docker curl jq openssl; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "$tool is missing" >&2
        exit 1
    fi
done
if ! docker compose version >/dev/null 2>&1; then
    echo "Docker Compose v2 is missing" >&2
    exit 1
fi
if ! docker info >/dev/null 2>&1; then
    echo "Docker is not running" >&2
    exit 1
fi

./scripts/init-env.sh
compose_any pull
echo "Installed. Add models and MCP servers to config/litellm.yaml and $LOCAL_FILE, then make up."
