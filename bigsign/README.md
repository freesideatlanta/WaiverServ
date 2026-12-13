# BigSign

BigSign displays Freeside's Meetup and Discord events.

## Hardware requirements

- a Raspberry Pi
- a portrait-oriented display

## SD card setup

[Build and flash the image](../README.md#build-an-sd-card-image), then
[configure the kiosk](../README.md#configure-the-kiosk). Add `bigsign.env` to
the `FIRMWARE` partition:

```sh
DISCORD_BOT_TOKEN=your_discord_bot_token
```

Check the fetch job with `journalctl -u bigsign-fetch`.

## Updating a running kiosk

From the repository root:

```sh
nixos-rebuild switch --flake .#bigsign --target-host admin@bigsign --sudo
```
