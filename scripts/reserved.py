#!/usr/bin/env python3
"""Run a shell command while holding this Mac's ai-swap reservation (models unloaded), as aibench runs do.
Usage: uv run python scripts/reserved.py REASON -- COMMAND..."""
import asyncio, subprocess, sys
from aibench.reserve import Reservation

async def main():
    reason, cmd = sys.argv[1], sys.argv[sys.argv.index("--") + 1:]
    async with Reservation({"url": "http://localhost:8080", "unload": True}, reason, console=None):
        return await asyncio.to_thread(subprocess.call, cmd)

sys.exit(asyncio.run(main()))
