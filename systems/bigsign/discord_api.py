"""Resolve Discord occurrence overrides before exposing events to the collector."""

import datetime

import discord
from pydantic import Field

from models import DiscordEvent, SourceModel


class _Override(SourceModel):
    event_id: str
    event_exception_id: str
    scheduled_start_time: str | None = None
    scheduled_end_time: str | None = None
    is_canceled: bool


class _Event(SourceModel):
    id: str
    name: str
    scheduled_start_time: str
    scheduled_end_time: str | None = None
    user_count: int = 0
    image: str | None = None
    guild_scheduled_event_exceptions: list[_Override] = Field(default_factory=list)


def _resolve(event: _Event) -> DiscordEvent | None:
    start = event.scheduled_start_time
    end = event.scheduled_end_time
    original = datetime.datetime.fromisoformat(start)

    for override in event.guild_scheduled_event_exceptions:
        # The snowflake identifies the original occurrence, even after a date change.
        occurrence = discord.utils.snowflake_time(int(override.event_exception_id))
        if override.event_id != event.id or occurrence != original:
            continue
        if override.is_canceled:
            return None

        start = override.scheduled_start_time or start
        end = override.scheduled_end_time or end
        break

    image_url = (
        f"https://cdn.discordapp.com/guild-events/{event.id}/{event.image}.png?size=1024"
        if event.image
        else None
    )
    return DiscordEvent(
        id=int(event.id),
        name=event.name,
        start_time=start,
        end_time=end,
        interested_count=event.user_count,
        imageurl=image_url,
    )


async def fetch_events(client: discord.Client, guild_id: int) -> list[DiscordEvent]:
    # ScheduledEvent omits occurrence overrides, so retain the raw response here.
    response = await client.http.get_scheduled_events(guild_id, with_user_count=True)
    events: list[DiscordEvent] = []
    for data in response:
        event = _resolve(_Event.model_validate(data))
        if event is not None:
            events.append(event)
    return events
