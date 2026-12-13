# WaiverServ

WaiverServ prompts Freeside visitors to sign a liability waiver at the door.

## Hardware requirements

- a Raspberry Pi 4 model B
- a portrait-oriented monitor
- a Topaz signature pad

## SD card setup

[Build and flash the image](../README.md#build-an-sd-card-image), then
[configure the kiosk](../README.md#configure-the-kiosk). For uploads, set up
[Google Drive sync](gdrive-sync.md).

## Updating a running kiosk

From the repository root:

```sh
nixos-rebuild switch --flake .#waiverserv --target-host admin@waiverserv --sudo
```

## Local development

From `waiverserv/`:

```sh
export WAIVER_SAVE_DIR="$HOME/waivers"
nix run ..
```

To run from source, use `nix develop .. -c python main.py`.

### Testing without a signature pad

If no pad is connected, run WaiverServ against a FIFO at `/dev/topaz`:

```sh
sudo mkfifo /dev/topaz && sudo chmod 666 /dev/topaz
nix run .. &
./fakepad.py
```
