import asyncio

import discord

from discord_api import fetch_events
from visher import Eventer

COLLECTION_TIMEOUT_SECONDS = 120


async def get_scheduled_events(tk: str) -> list[Eventer]:
    """Get scheduled events from the bot's first Discord server."""
    intents = discord.Intents.default()
    intents.guild_scheduled_events = True
    client = discord.Client(intents=intents)
    all_events: list[Eventer] = []
    collection_error: Exception | None = None

    @client.event
    async def on_ready() -> None:
        nonlocal collection_error
        print("Logged in")
        try:
            if not client.guilds:
                raise RuntimeError("Discord bot is not connected to any server")
            guild = client.guilds[0]
            events = await fetch_events(client, guild.id)
            all_events.extend(Eventer.from_discord(event) for event in events)
        except Exception as error:
            # Discord dispatches callbacks in a task; propagate failure to the caller.
            collection_error = error
        finally:
            await client.close()

    try:
        async with asyncio.timeout(COLLECTION_TIMEOUT_SECONDS):
            await client.start(tk)
    finally:
        if not client.is_closed():
            await client.close()
    if collection_error is not None:
        raise collection_error
    return all_events


def discordEvents(tk: str) -> list[Eventer]:
    return asyncio.run(get_scheduled_events(tk))
