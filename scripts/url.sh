#!/bin/sh
# Prints the address of the running gateway on this machine, with the host
# port that make up gave it.
. "$(dirname "$0")/lib.sh"

address=$(compose_any port litellm 4000 2>/dev/null || true)
if [ -z "$address" ]; then
    echo "The gateway is not running: make up" >&2
    exit 1
fi
echo "http://localhost:${address##*:}"
