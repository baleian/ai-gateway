#!/bin/sh
# Deletes the images of the gateway and of the local MCP servers, .env and
# .gateway-port. make distclean runs make clean first.
. "$(dirname "$0")/lib.sh"

images=$(compose_any config --images 2>/dev/null || true)
if [ -n "$images" ]; then
    # One image per word.
    # shellcheck disable=SC2086
    docker image rm $images || true
fi
rm -f .env .gateway-port
