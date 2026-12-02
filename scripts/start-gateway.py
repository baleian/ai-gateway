"""Starts LiteLLM in its container with config/litellm.yaml and the MCP
servers of local-mcp-servers.yaml.

make up passes those servers in LOCAL_MCP_SERVERS, as JSON. A server of the
same name in config/litellm.yaml is merged over the generated entry, field
by field. The result is written to /tmp/ai-gateway and LiteLLM is started
on it.

GATEWAY_AUTH=false adds the custom auth of gateway_auth.py: the models and
the MCP servers then take requests without a key, while the admin API and
the admin UI keep taking the master key.

LOCALHOST_PORTS lists ports of the Docker host that the gateway reaches as
its own localhost: localhost-ports.py forwards them, and LiteLLM may fetch
URLs there.
"""

import importlib.util
import json
import os
import shutil
import subprocess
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

# Port 4000 of the container's localhost is the gateway itself.
ports = (os.environ.get("LOCALHOST_PORTS") or "").replace(",", " ").split()
if not all(port.isdigit() and 0 < int(port) < 65536 and int(port) != 4000 for port in ports):
    sys.exit(f"LOCALHOST_PORTS lists ports of the host other than 4000, such as 8082,9000, not {' '.join(ports)!r}")
if ports:
    # LiteLLM fetches a URL that it is given, such as that of an agent's
    # card, from a host that is not public only if this setting lists it.
    settings = config.get("litellm_settings") or {}
    allowed = settings.get("user_url_allowed_hosts") or []
    allowed = [allowed] if isinstance(allowed, str) else list(allowed)
    for port in ports:
        allowed += [host for host in (f"localhost:{port}", f"127.0.0.1:{port}") if host not in allowed]
    settings["user_url_allowed_hosts"] = allowed
    config["litellm_settings"] = settings

with open(TARGET, "w") as file:
    yaml.safe_dump(config, file, sort_keys=False)

if local:
    print("Local MCP servers: " + ", ".join(sorted(local)), file=sys.stderr, flush=True)
if ports:
    # Outlives this script, which LiteLLM replaces below.
    subprocess.Popen([sys.executable, "-I", os.path.join(SCRIPTS, "localhost-ports.py"), *ports])
    print("Ports of the host as localhost: " + ", ".join(ports), file=sys.stderr, flush=True)

entrypoint = "/app/docker-entrypoint.sh"
os.execv(entrypoint, [entrypoint, "--config", TARGET, "--port", "4000"])
