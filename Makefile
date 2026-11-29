# The AI gateway: LiteLLM, and the MCP servers of local-mcp-servers.yaml,
# run with Docker Compose.
#
#   make install   check the tools, write .env with new keys, pull the images
#   make up        start the gateway, wait until it is healthy, print its port
#   make check     check its health, models and MCP servers
#   make down      stop it, keeping its database
#   make clean     stop it and delete its database
#
# make help lists every target.

SHELL := /bin/bash
COMPOSE ?= docker compose
ENV_FILE := .env

# Recipes that need the settings read .env first.
LOAD_ENV := set -a && . ./$(ENV_FILE) && set +a

# Every compose command covers the gateway and the local MCP servers.
export COMPOSE_FILE := compose.yaml$(if $(wildcard local-mcp-servers.yaml),:local-mcp-servers.yaml)

# Compose refuses to read compose.yaml without the gateway's secrets.
# Pulling, stopping and deleting do not use them, so these work without.
COMPOSE_ANYWAY := LITELLM_MASTER_KEY=- LITELLM_SALT_KEY=- POSTGRES_PASSWORD=- $(COMPOSE)

.DEFAULT_GOAL := help

.PHONY: help
help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  \033[36m%-11s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# --- Setup -----------------------------------------------------------------

.PHONY: install
install: prerequisites ## Check the tools, write .env with new keys and pull the images
	./scripts/init-env.sh
	@$(COMPOSE_ANYWAY) pull
	@echo "Installed. Add models and MCP servers to config/litellm.yaml and local-mcp-servers.yaml, then make up."

.PHONY: prerequisites
prerequisites:
	@for tool in docker curl jq openssl; do \
		command -v $$tool >/dev/null || { echo "$$tool is missing" >&2; exit 1; }; \
	done
	@docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is missing" >&2; exit 1; }
	@docker info >/dev/null 2>&1 || { echo "Docker is not running" >&2; exit 1; }

$(ENV_FILE):
	@echo "There is no $(ENV_FILE): run make install first." >&2
	@exit 1

# --- Running ---------------------------------------------------------------

.PHONY: up
up: $(ENV_FILE) ## Start, or apply a changed .env or local-mcp-servers.yaml; prints the port
	@./scripts/up.sh

.PHONY: down
down: ## Stop the gateway, keeping its database
	@$(COMPOSE_ANYWAY) down --remove-orphans

.PHONY: restart
restart: $(ENV_FILE) ## Restart the gateway, to read a changed config/litellm.yaml
	@$(COMPOSE_ANYWAY) restart litellm
	@./scripts/up.sh

.PHONY: status
status: $(ENV_FILE) ## Show the containers, their health and the gateway's address
	@$(COMPOSE_ANYWAY) ps
	@./scripts/url.sh 2>/dev/null || true

.PHONY: logs
logs: $(ENV_FILE) ## Follow the gateway's logs
	@$(COMPOSE_ANYWAY) logs --follow --tail 200 litellm

.PHONY: check
check: $(ENV_FILE) ## Check health, models and MCP servers; HEADERS='name: value;...' for MCP
	./scripts/check.sh

# --- Keys --------------------------------------------------------------------

.PHONY: master-key
master-key: $(ENV_FILE) ## Print the master key (the admin key, and the admin UI's password)
	@$(LOAD_ENV) && echo "$$LITELLM_MASTER_KEY"

# make key NAME=<client> makes a key for one client. It can use every model
# and every MCP server; the admin UI narrows a key.
NAME ?= client
.PHONY: key
key: $(ENV_FILE) ## Make a virtual key for a client: make key NAME=<client>
	@url=$$(./scripts/url.sh) && $(LOAD_ENV) && curl -fsS -X POST "$$url/key/generate" \
		-H "Authorization: Bearer $$LITELLM_MASTER_KEY" \
		-H 'Content-Type: application/json' \
		--data '{"key_alias": "$(NAME)"}' | jq -r '"\(.key_alias): \(.key)"'

# --- Cleaning ----------------------------------------------------------------

.PHONY: clean
clean: ## Stop the gateway and delete its database (keys, spend logs, added models)
	@$(COMPOSE_ANYWAY) down --volumes --remove-orphans

.PHONY: distclean
distclean: clean ## make clean, then delete .env and the images too
	-@$(COMPOSE_ANYWAY) config --images | xargs -r docker image rm
	rm -f $(ENV_FILE) .gateway-port
