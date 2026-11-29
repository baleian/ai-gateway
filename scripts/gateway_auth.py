"""LiteLLM custom auth of the gateway, used when GATEWAY_AUTH=false.

The API routes, those of the models and of the MCP servers, take every
request, with a key or without, as the gateway's own: the hook hands
LiteLLM the master key in place of the caller's. Every other route, such as
the admin API and the admin UI's login, keeps LiteLLM's own key check: the
hook returns None, and LiteLLM checks the caller's key as usual.

LiteLLM reads a string or None returned this way only through the wrapper
of litellm_enterprise, which start-gateway.py checks is installed.
"""

import re

from litellm.proxy._types import LiteLLMRoutes
from litellm.proxy.auth.auth_utils import get_request_route
from litellm.proxy.auth.route_checks import RouteChecks

# /<server>/mcp, the address of one MCP server, and nothing under it.
_SERVER_MCP = re.compile(r"^/[^/]+/mcp/?$")


def _is_api_route(route):
    # Adding, changing and listing MCP servers is the admin's.
    if RouteChecks.check_route_access(route=route, allowed_routes=LiteLLMRoutes.mcp_management_routes.value):
        return False
    return RouteChecks.is_llm_api_route(route) or bool(_SERVER_MCP.match(route))


async def user_api_key_auth(request, api_key):
    from litellm.proxy.proxy_server import master_key

    if _is_api_route(get_request_route(request)):
        return master_key
    return None
