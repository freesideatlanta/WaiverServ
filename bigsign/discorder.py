import asyncio

import discord

from discord_api import fetch_events
from visher import Eventer

COLLECTION_TIMEOUT_SECONDS = 120


async def get_scheduled_events(tk: str) -> list[Eventer]:
    """Get scheduled events from the bot's first Discord server."""
    async with (
        discord.Client(intents=discord.Intents.none()) as client,
        asyncio.timeout(COLLECTION_TIMEOUT_SECONDS),
    ):
        await client.login(tk)
        guilds = [
            guild async for guild in client.fetch_guilds(limit=1, with_counts=False)
        ]
        if not guilds:
            raise RuntimeError("Discord bot is not connected to any server")

        events = await fetch_events(client, guilds[0].id)
        return [Eventer.from_discord(event) for event in events]


def discordEvents(tk: str) -> list[Eventer]:
    return asyncio.run(get_scheduled_events(tk))
