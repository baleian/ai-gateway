#!/bin/sh
# Writes .env from .env.example when it is missing, and fills in each of the
# gateway's secrets that is empty. A value that is already set is kept, so
# this can run any number of times.
set -eu
. "$(dirname "$0")/lib.sh"

if [ ! -f .env ]; then
    (umask 077 && cp .env.example .env)
    echo "Wrote .env from .env.example"
fi

random() {
    openssl rand -hex "$1"
}

fill() {
    name=$1
    value=$2
    if grep -q "^$name=$" .env; then
        # Not sed -i, which BSD and GNU sed take differently. Writing back
        # with cat keeps the file and its mode.
        edited=$(temp_file)
        sed "s|^$name=\$|$name=$value|" .env > "$edited"
        cat "$edited" > .env
        rm -f "$edited"
        echo "Generated $name"
    elif ! grep -q "^$name=" .env; then
        printf '%s=%s\n' "$name" "$value" >> .env
        echo "Generated $name"
    fi
}

# LiteLLM takes a master key only if it starts with sk-.
fill LITELLM_MASTER_KEY "sk-$(random 24)"
fill LITELLM_SALT_KEY "$(random 32)"
fill POSTGRES_PASSWORD "$(random 16)"
