#!/bin/sh
# key.sh [NAME] makes a virtual key for one client. It can use every model
# and every MCP server; the admin UI narrows a key.
set -eu
. "$(dirname "$0")/lib.sh"
require_env

name=${1:-client}
url=$(./scripts/url.sh)
config=$(temp_file)
trap 'rm -f "$config"' EXIT
curl_config "$config"
jq -n --arg alias "$name" '{key_alias: $alias}' |
    curl -fsS -X POST "$url/key/generate" -K "$config" -H 'Content-Type: application/json' --data @- |
    jq -r '"\(.key_alias): \(.key)"'
