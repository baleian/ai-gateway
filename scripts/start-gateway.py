"""Starts LiteLLM in its container with config/litellm.yaml and the MCP
servers of local-mcp-servers.yaml.

make up passes those servers in LOCAL_MCP_SERVERS, as JSON. A server of the
same name in config/litellm.yaml is merged over the generated entry, field
by field. The result is written to /tmp/ai-gateway and LiteLLM is started
on it.

GATEWAY_AUTH=false adds the custom auth of gateway_auth.py: the models and
the MCP servers then take requests without a key, while the admin API and
the admin UI keep taking the master key.
"""

import importlib.util
import json
import os
import shutil
import sys

import yaml

CONFIG_DIR = "/app/config"
SOURCE = os.path.join(CONFIG_DIR, "litellm.yaml")
TARGET_DIR = "/tmp/ai-gateway"
TARGET = os.path.join(TARGET_DIR, "litellm.yaml")
SCRIPTS = os.path.dirname(os.path.abspath(__file__))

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

os.makedirs(TARGET_DIR, exist_ok=True)

auth = (os.environ.get("GATEWAY_AUTH") or "true").strip().lower()
if auth in ("false", "no", "off", "0"):
    settings = config.get("general_settings") or {}
    if settings.get("custom_auth"):
        sys.exit("GATEWAY_AUTH=false sets general_settings.custom_auth: remove the one in config/litellm.yaml")
    # Only this wrapper lets a custom auth hand a request back to LiteLLM.
    if importlib.util.find_spec("litellm_enterprise.proxy.auth.user_api_key_auth") is None:
        sys.exit("GATEWAY_AUTH=false needs litellm_enterprise, which this LiteLLM image does not have")
    # LiteLLM finds the module next to the config that names it.
    shutil.copy(os.path.join(SCRIPTS, "gateway_auth.py"), TARGET_DIR)
    settings["custom_auth"] = "gateway_auth.user_api_key_auth"
    # The hook never admits a caller itself, so LiteLLM's checks all run;
    # this only says so, and silences LiteLLM's warning that they might not.
    settings["custom_auth_run_common_checks"] = True
    config["general_settings"] = settings
    print("Authentication is off for the models and MCP servers.", file=sys.stderr, flush=True)
elif auth not in ("true", "yes", "on", "1"):
    sys.exit(f"GATEWAY_AUTH is true or false, not {auth!r}")

with open(TARGET, "w") as file:
    yaml.safe_dump(config, file, sort_keys=False)

if local:
    print("Local MCP servers: " + ", ".join(sorted(local)), file=sys.stderr, flush=True)

entrypoint = "/app/docker-entrypoint.sh"
os.execv(entrypoint, [entrypoint, "--config", TARGET, "--port", "4000"])
