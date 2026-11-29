"""Starts LiteLLM in its container with config/litellm.yaml and the MCP
servers of local-mcp-servers.yaml.

make up passes those servers in LOCAL_MCP_SERVERS, as JSON. A server of the
same name in config/litellm.yaml is merged over the generated entry, field
by field. The result is written to /tmp and LiteLLM is started on it.
"""

import json
import os
import sys

import yaml

CONFIG_DIR = "/app/config"
SOURCE = os.path.join(CONFIG_DIR, "litellm.yaml")
TARGET = "/tmp/litellm.yaml"

with open(SOURCE) as file:
    config = yaml.safe_load(file) or {}

local = json.loads(os.environ.get("LOCAL_MCP_SERVERS") or "{}")
configured = config.get("mcp_servers") or {}
servers = {name: {**entry, **(configured.get(name) or {})} for name, entry in local.items()}
servers.update({name: entry for name, entry in configured.items() if name not in local})

config["model_list"] = config.get("model_list") or []
config["mcp_servers"] = servers
# Included files are found next to litellm.yaml, not next to the copy.
if isinstance(config.get("include"), list):
    config["include"] = [os.path.join(CONFIG_DIR, path) for path in config["include"]]

with open(TARGET, "w") as file:
    yaml.safe_dump(config, file, sort_keys=False)

if local:
    print("Local MCP servers: " + ", ".join(sorted(local)), file=sys.stderr, flush=True)

entrypoint = "/app/docker-entrypoint.sh"
os.execv(entrypoint, [entrypoint, "--config", TARGET, "--port", "4000"])
