"""Forwards ports of the gateway's own localhost to the Docker host.

start-gateway.py runs it with the ports of LOCALHOST_PORTS. With 8082 among
them, http://localhost:8082 in the gateway's container is the server that
listens on port 8082 of the host, as it is for a program on the host.
"""

import asyncio
import sys

HOST = "host.docker.internal"
# localhost is both of these in the container. LiteLLM connects to the first
# address that the name resolves to, which is ::1.
LOOPBACKS = ("127.0.0.1", "::1")


async def copy(reader, writer):
    """Copies a stream to writer, and ends writer's stream with it."""
    while data := await reader.read(65536):
        writer.write(data)
        await writer.drain()
    writer.write_eof()


def forwarding(port):
    async def forward(reader, writer):
        try:
            host_reader, host_writer = await asyncio.open_connection(HOST, port)
        except OSError as error:
            print(f"localhost:{port}: no server on the host: {error}", file=sys.stderr, flush=True)
            writer.close()
            return
        try:
            async with asyncio.TaskGroup() as both:
                both.create_task(copy(reader, host_writer))
                both.create_task(copy(host_reader, writer))
        except* OSError:
            # One side broke the connection off, so the other is closed too.
            pass
        finally:
            writer.close()
            host_writer.close()

    return forward


async def main(ports):
    servers = []
    for port in ports:
        for address in LOOPBACKS:
            try:
                servers.append(await asyncio.start_server(forwarding(port), address, port))
            except OSError as error:
                # A container without IPv6 has no ::1.
                print(f"localhost:{port}: not forwarded at {address}: {error}", file=sys.stderr, flush=True)
    await asyncio.gather(*(server.serve_forever() for server in servers))


asyncio.run(main([int(port) for port in sys.argv[1:]]))
