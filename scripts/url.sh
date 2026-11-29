#!/bin/sh
# Prints the address of the running gateway on this machine, with the host
# port that make up gave it.
set -eu

cd "$(dirname "$0")/.."

# Compose wants the gateway's secrets to read compose.yaml, though asking a
# running container for its port does not use them.
address=$(LITELLM_MASTER_KEY=- LITELLM_SALT_KEY=- POSTGRES_PASSWORD=- \
    docker compose port litellm 4000 2>/dev/null || true)
if [ -z "$address" ]; then
    echo "The gateway is not running: make up" >&2
    exit 1
fi
echo "http://localhost:${address##*:}"
