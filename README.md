# AI Gateway

A [LiteLLM](https://docs.litellm.ai/docs/simple_proxy) gateway for models and
MCP servers, set up with Docker Compose and `make`. See the LiteLLM
documentation for how the proxy works and how to configure it.

## Requirements

Docker with Compose v2, `make`, `curl`, `jq` and `openssl`.

## Install

```bash
make install
```

This writes `.env` from `.env.example`, generates the gateway's secrets and
pulls the images.

## Configure

- **Models and remote MCP servers**: add them to `config/litellm.yaml`, which
  has an example of each. Write the values they need in `.env` and read them
  as `os.environ/NAME`.
- **Local MCP servers**: add containers to `local-mcp-servers.yaml`, which has
  GitHub and Grafana as examples. `make up` runs them on the gateway's network,
  without host ports, and adds each service that has an `ai-gateway.mcp.port`
  label to the gateway as `/<service>/mcp`. A server must serve MCP over HTTP
  in its container. Values of `.env` can be used there as `${NAME}`.
- **Host port**: `GATEWAY_PORT` in `.env`. When it is empty, `make up` chooses
  a free port from 4000 up, keeps it and prints it. `GATEWAY_BIND` is
  `127.0.0.1` by default.
- **Authentication**: `GATEWAY_AUTH` in `.env`. With `true`, every caller
  sends a key. With `false`, the models and the MCP servers take requests
  without a key, and the admin UI and API still take the master key.
- **Servers on the Docker host**: the gateway reaches them as
  `host.docker.internal`. To reach them as `localhost` too, list their ports
  in `LOCALHOST_PORTS` in `.env`, such as `8082,9000`: `http://localhost:8082`
  in the gateway is then the server on port 8082 of the host, and LiteLLM may
  fetch URLs there, such as an agent's card.

## Run

```bash
make up
```

```bash
make check
```

| Command | |
| --- | --- |
| `make up` | Start, or apply a change to `.env` or `local-mcp-servers.yaml` |
| `make restart` | Read a changed `config/litellm.yaml` |
| `make down` | Stop, keeping the database |
| `make status` | Containers and the gateway's address |
| `make logs` | Follow the gateway's logs |
| `make check` | Check health, models and MCP servers; `HEADERS='name: value;...'` adds headers to the MCP requests |
| `make key NAME=<client>` | Make a virtual key for a client |
| `make master-key` | Print the master key |
| `make clean` | Stop and delete the database |
| `make distclean` | `make clean`, then delete `.env`, `.gateway-port` and the images |

## Use

Authenticate with `Authorization: Bearer <key>`, where the key is a virtual
key from `make key` or the master key, unless `GATEWAY_AUTH` is `false`.

- Models: `http://localhost:<port>/v1`, in the OpenAI and Anthropic formats.
- MCP servers: `http://localhost:<port>/<server>/mcp` over Streamable HTTP,
  and all of them at `/mcp`.
- Headers for a backend: `x-*` headers are passed on to the model servers.
  An MCP server gets `x-mcp-<server>-<header>` as `<header>`, such as
  `x-mcp-github-authorization: Bearer <token>`.

```bash
curl -X POST http://localhost:4000/github/mcp \
  -H "Authorization: Bearer $KEY" \
  -H "x-mcp-github-authorization: Bearer $GITHUB_TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  --data '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"1"}}}'
```

The admin UI is at `http://localhost:<port>/ui`, as user `admin` with the
master key as password.
