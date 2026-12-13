# Freeside kiosks

- [WaiverServ](waiverserv/README.md): entry kiosk for signing liability waivers.
- [BigSign](bigsign/README.md): digital sign for Meetup and Discord events.

## Build an SD card image

On x86_64, use an aarch64 builder or emulation
(`boot.binfmt.emulatedSystems = [ "aarch64-linux" ];` on NixOS).

From the repository root, run the command for your kiosk:

```sh
# WaiverServ
nix build .#nixosConfigurations.waiverserv.config.system.build.sdImage

# BigSign
nix build .#nixosConfigurations.bigsign.config.system.build.sdImage
```

## Flash the image

Use `lsblk` to identify the SD card device, then replace `/dev/sdX` below:

```sh
zstdcat result/sd-image/*.img.zst | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

## Configure the kiosk

Before booting the kiosk, add the settings below to the SD card partition
labelled `FIRMWARE`. To change them later, shut down the kiosk and edit the
files on the card.

The `waiverserv-provision` service copies them into place on boot. Files that
aren't present are left alone, so an existing configuration survives.

### Wi-Fi

Create `wifi.txt` on the partition: network name on the first line, password on
the second.

```
Freeside
hunter2hunter2
```

Leave the second line empty for an open network. To check it worked, SSH in
(see below) and run:

```sh
systemctl status waiverserv-provision
sudo wpa_cli status
```

### SSH access

The kiosk has no password login. To administer it, drop your SSH public key on
the partition as `authorized_keys` (one key per line, the usual
`~/.ssh/id_ed25519.pub` contents). It's installed for the `admin` account,
which has passwordless `sudo`. Password authentication is disabled, so the key
is the only way in.

```sh
ssh admin@waiverserv    # or admin@bigsign
```
