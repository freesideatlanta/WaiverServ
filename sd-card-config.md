# Configuring a kiosk from its SD card

WaiverServ and BigSign read settings at boot from the SD card partition
labelled `FIRMWARE`. To change them without rebuilding the image, shut down the
kiosk, edit the files on the card from a laptop, then reinsert the card and boot.

The `waiverserv-provision` service copies them into place on boot. Files that
aren't present are left alone, so an existing configuration survives.

## Wi-Fi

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

## SSH access

The kiosk has no password login. To administer it, drop your SSH public key on
the partition as `authorized_keys` (one key per line, the usual
`~/.ssh/id_ed25519.pub` contents). It's installed for the `admin` account,
which has passwordless `sudo`. Password authentication is disabled, so the key
is the only way in.

```sh
ssh admin@waiverserv    # or admin@<its IP>
```

## WaiverServ: Google Drive

Put `rclone.conf` and `sa-key.json` on the partition — see [gdrive-sync.md](gdrive-sync.md).

## BigSign: Discord

Create `bigsign.env` on the partition with one line:

```sh
DISCORD_BOT_TOKEN=your_discord_bot_token
```

Check the fetch job with `journalctl -u bigsign-fetch`.

## Security note

Anyone with the card can read credentials on the FAT partition. Once the kiosk
has booted, you can remove the credential files from `FIRMWARE` without removing
the installed copies.
