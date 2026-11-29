"""Starts LiteLLM in its container with config/litellm.yaml and the MCP
servers of local-mcp-servers.yaml.

make up passes those servers in LOCAL_MCP_SERVERS, as JSON. A server of the
same name in config/litellm.yaml is merged over the generated entry, field
by field. The result is written to /tmp and LiteLLM is started on it.

GATEWAY_AUTH=false starts LiteLLM without a master key, which LiteLLM
reads from the config or from LITELLM_MASTER_KEY, and with its permission
to start so: it then asks no caller for a key.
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

auth = (os.environ.get("GATEWAY_AUTH") or "true").strip().lower()
if auth in ("false", "no", "off", "0"):
    settings = config.get("general_settings") or {}
    settings.pop("master_key", None)
    # LiteLLM refuses to start without a master key unless told to.
    settings["dangerously_permit_weak_or_unset_master_key"] = True
    config["general_settings"] = settings
    os.environ.pop("LITELLM_MASTER_KEY", None)
    print("Authentication is off: no caller needs a key.", file=sys.stderr, flush=True)
elif auth not in ("true", "yes", "on", "1"):
    sys.exit(f"GATEWAY_AUTH is true or false, not {auth!r}")

with open(TARGET, "w") as file:
    yaml.safe_dump(config, file, sort_keys=False)

if local:
    print("Local MCP servers: " + ", ".join(sorted(local)), file=sys.stderr, flush=True)

entrypoint = "/app/docker-entrypoint.sh"
os.execv(entrypoint, [entrypoint, "--config", TARGET, "--port", "4000"])
