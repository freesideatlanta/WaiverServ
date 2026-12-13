# WaiverServ

WaiverServ prompts Freeside visitors to sign a liability waiver at the door.

## Hardware requirements

- a Raspberry Pi 4 model B
- a portrait-oriented monitor
- a Topaz signature pad

Run the commands below from `waiverserv/`.

## Running

```sh
export WAIVER_SAVE_DIR="$HOME/waivers"
nix run ..
```

To run from source, use `nix develop .. -c python main.py`.
See [Google Drive sync](gdrive-sync.md) to set up uploads.

## SD card image

```
nix build ..#nixosConfigurations.waiverserv.config.system.build.sdImage
```

See [SD card setup](../sd-card-config.md) to flash and configure the image.

## Updating a running kiosk

```sh
nixos-rebuild switch --flake ..#waiverserv --target-host admin@192.168.1.101 --sudo
```

## Testing without a signature pad

If no pad is connected, run WaiverServ against a FIFO at `/dev/topaz`:

```sh
sudo mkfifo /dev/topaz && sudo chmod 666 /dev/topaz
nix run .. &
./fakepad.py
```
