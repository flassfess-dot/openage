"""One-connection loopback TCP delay probe; never changes system network settings."""
import argparse
import asyncio
import json
import socket
import time
from pathlib import Path


async def main(args):
    ended = asyncio.Event()
    statistics = {"one_way_delay_ms": args.delay_ms, "directions": {}}

    def save():
        args.report.write_text(json.dumps(statistics, indent=2), encoding="utf-8")

    async def forward(reader, writer, direction):
        queue = asyncio.Queue(maxsize=128)
        records = []
        statistics["directions"][direction] = {"hashes": records}

        async def collect():
            buffer = b""
            while data := await reader.read(65536):
                observed = time.monotonic()
                await queue.put((observed + args.delay_ms / 1000, data))
                buffer += data
                while b"\n" in buffer:
                    line, buffer = buffer.split(b"\n", 1)
                    packet = json.loads(line)
                    if packet.get("kind") == "hash":
                        records.append({"tick": packet["tick"], "seconds": observed})
                        if len(records) > 1:
                            statistics["directions"][direction]["ticks_per_second"] = (
                                (records[-1]["tick"] - records[0]["tick"])
                                / (records[-1]["seconds"] - records[0]["seconds"])
                            )
                        save()
            await queue.put((time.monotonic() + args.delay_ms / 1000, None))

        async def deliver():
            while True:
                deadline, data = await queue.get()
                await asyncio.sleep(max(0, deadline - time.monotonic()))
                if data is None:
                    writer.close()
                    return
                writer.write(data)
                await writer.drain()

        tasks = [asyncio.create_task(collect()), asyncio.create_task(deliver())]
        try:
            await asyncio.gather(*tasks)
        finally:
            for task in tasks:
                task.cancel()
            writer.close()

    async def connected(client_reader, client_writer):
        try:
            host_reader, host_writer = await asyncio.open_connection("127.0.0.1", args.target_port)
            for writer in (host_writer, client_writer):
                writer.get_extra_info("socket").setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            await asyncio.gather(
                forward(client_reader, host_writer, "client_to_host"),
                forward(host_reader, client_writer, "host_to_client"),
            )
        except (ConnectionError, OSError) as error:
            statistics["closed"] = str(error)
        finally:
            client_writer.close()
            save()
            ended.set()

    args.report.parent.mkdir(parents=True, exist_ok=True)
    async with await asyncio.start_server(connected, "127.0.0.1", args.listen_port):
        print(f"Loopback delay probe ready on {args.listen_port}", flush=True)
        await asyncio.wait_for(ended.wait(), timeout=240)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen-port", required=True, type=int)
    parser.add_argument("--target-port", required=True, type=int)
    parser.add_argument("--delay-ms", required=True, type=float)
    parser.add_argument("--report", required=True, type=Path)
    arguments = parser.parse_args()
    if not 0 <= arguments.delay_ms <= 2000:
        parser.error("delay must be between 0 and 2000 ms")
    asyncio.run(main(arguments))
