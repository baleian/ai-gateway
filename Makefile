# The AI gateway: LiteLLM, and the MCP servers of local-mcp-servers.yaml,
# run with Docker Compose.
#
#   make install   check the tools, write .env with new keys, pull the images
#   make up        start the gateway, wait until it is healthy, print its port
#   make check     check its health, models and MCP servers
#   make down      stop it, keeping its database
#   make clean     stop it and delete its database
#
# POSIX make only, for GNU make and the BSD makes alike: the work is done by
# the POSIX sh scripts in scripts/. The first target, help, is the default.

.PHONY: help install up down restart status logs check master-key key clean distclean

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  \033[36m%-11s\033[0m %s\n", $$1, $$2}' Makefile

install: ## Check the tools, write .env with new keys and pull the images
	@./scripts/install.sh

up: ## Start, or apply a changed .env or local-mcp-servers.yaml; prints the port
	@./scripts/up.sh

down: ## Stop the gateway, keeping its database
	@./scripts/compose.sh down --remove-orphans

restart: ## Restart the gateway, to read a changed config/litellm.yaml
	@./scripts/compose.sh restart litellm
	@./scripts/up.sh

status: ## Show the containers, their health and the gateway's address
	@./scripts/compose.sh ps
	@./scripts/url.sh 2>/dev/null || true

logs: ## Follow the gateway's logs
	@./scripts/compose.sh logs --follow --tail 200 litellm

check: ## Check health, models and MCP servers; HEADERS='name: value;...' for MCP
	@./scripts/check.sh

master-key: ## Print the master key (the admin key, and the admin UI's password)
	@./scripts/master-key.sh

key: ## Make a virtual key for a client: make key NAME=<client>
	@./scripts/key.sh "$${NAME:-client}"

clean: ## Stop the gateway and delete its database (keys, spend logs, added models)
	@./scripts/compose.sh down --volumes --remove-orphans

distclean: clean ## make clean, then delete .env and the images too
	@./scripts/distclean.sh
