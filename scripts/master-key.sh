#!/bin/sh
# Prints the master key: the admin key of the API, and the admin UI's
# password.
. "$(dirname "$0")/lib.sh"
require_env

printf '%s\n' "$(setting LITELLM_MASTER_KEY)"
