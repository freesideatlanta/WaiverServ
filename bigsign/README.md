# BigSign

## NixOS

From `bigsign/`, build the SD card image:

```sh
nix build ..#nixosConfigurations.bigsign.config.system.build.sdImage
```

Follow the [SD card setup](../sd-card-config.md) and add `bigsign.env` to the
`FIRMWARE` partition:

```sh
DISCORD_BOT_TOKEN=your_discord_bot_token
```

Check the fetch job with `journalctl -u bigsign-fetch`.
