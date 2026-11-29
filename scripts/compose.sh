#!/bin/sh
# Runs docker compose on the gateway's files, for the commands that do not
# need its secrets: pull, down, restart, ps, logs, config.
. "$(dirname "$0")/lib.sh"

compose_any "$@"
