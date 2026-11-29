#!/bin/sh
# Writes .env from .env.example when it is missing, and fills in each of the
# gateway's secrets that is empty. A value that is already set is kept, so
# this can run any number of times.
set -eu

cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
    cp .env.example .env
    chmod 600 .env
    echo "Wrote .env from .env.example"
fi

random() {
    openssl rand -hex "$1"
}

fill() {
    name=$1
    value=$2
    if grep -q "^$name=$" .env; then
        sed -i "s|^$name=$|$name=$value|" .env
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
