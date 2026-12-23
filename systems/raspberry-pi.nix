{
  pkgs,
  lib,
  modulesPath,
  options,
  ...
}:
let
  wifiConfig = "/etc/wpa_supplicant/imperative.conf";
  # Match wpa_passphrase without putting the password in process arguments.
  derivePsk = pkgs.writeText "derive-wifi-psk.py" ''
    import hashlib
    import sys

    password = sys.stdin.buffer.read()
    if not 8 <= len(password) <= 63:
        sys.exit(1)

    ssid = bytes.fromhex(sys.argv[1])
    print(hashlib.pbkdf2_hmac("sha1", password, ssid, 4096, 32).hex())
  '';

  internetWatchdog = pkgs.writeText "internet-watchdog.py" ''
    import os
    import subprocess
    import time
    from pathlib import Path

    urls = (
        "https://connectivitycheck.gstatic.com/generate_204",
        "https://cp.cloudflare.com/generate_204",
    )

    def reachable(url):
        result = subprocess.run(
            ["${pkgs.curl}/bin/curl", "--disable", "--silent", "--max-time", "5",
             "--output", "/dev/null", "--write-out", "%{response_code}", url],
            capture_output=True,
        )
        return result.returncode == 0 and result.stdout == b"204"

    # Keep the marker across boots so one outage can't cause a reboot loop.
    rebooted = Path(os.environ["STATE_DIRECTORY"]) / "rebooted"
    offline_since = None
    while True:
        online = any(reachable(url) for url in urls)
        now = time.monotonic()
        if online:
            offline_since = None
            rebooted.unlink(missing_ok=True)
        elif offline_since is None:
            offline_since = now
        elif now - offline_since >= 30 * 60 and not rebooted.exists():
            rebooted.touch()
            print("Internet unavailable for 30 minutes; rebooting", flush=True)
            if subprocess.run(["${pkgs.systemd}/bin/systemctl", "reboot"]).returncode:
                rebooted.unlink()

        time.sleep(60)
  '';
in
{
  imports = [ "${modulesPath}/installer/sd-card/sd-image-aarch64.nix" ];

  disabledModules = [ "profiles/base.nix" ];
  system.stateVersion = "26.11";

  # Don't copy host xattrs into the image. Fakeroot can't read SELinux labels.
  sdImage.rootFilesystemImage = options.sdImage.rootFilesystemImage.default.overrideAttrs (old: {
    buildCommand =
      lib.replaceString "fakeroot mkfs.ext4 " "fakeroot mkfs.ext4 -E no_copy_xattrs "
        old.buildCommand;
  });

  sdImage.populateFirmwareCommands = lib.mkAfter ''
    chmod +w firmware/config.txt
    printf '\n[all]\ndtoverlay=vc4-kms-v3d\n' >> firmware/config.txt
  '';

  # Linux 6.18's Pi 5 device tree exposes HDMI but not the V3D GPU.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # extlinux loads its own DTB, bypassing firmware overlay parameters.
  # Reserve enough CMA for >1080p scanout without lifting the Pi 5's 1 GiB DMA limit.
  boot.kernelParams = [ "cma=128M@0-1G" ];

  hardware.graphics.enable = true;

  users.users.admin = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
  };
  security.sudo.extraRules = [
    {
      users = [ "admin" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
  };
  time.timeZone = "America/New_York";

  networking.useNetworkd = true;
  services.resolved = {
    enable = true;
    settings.Resolve.MulticastDNS = "yes";
  };
  systemd.network.networks."99-wireless-client-dhcp".networkConfig.MulticastDNS = true;
  networking.firewall.allowedUDPPorts = [ 5353 ];

  systemd.services.internet-watchdog = {
    description = "Reboot after a sustained internet outage";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 ${internetWatchdog}";
      Restart = "on-failure";
      RestartSec = "1min";
      StateDirectory = "internet-watchdog";
    };
  };

  nix.settings.trusted-users = [ "admin" ];
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  environment.systemPackages = [ pkgs.btop ];
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    vimAlias = true;
    viAlias = true;
  };

  hardware.enableRedistributableFirmware = lib.mkForce false;
  hardware.firmware = [
    # Linux 7.3 identifies the Pi 5 D0 as raspberrypi,5-model-b-d0. brcmfmac
    # uses that name for Wi-Fi firmware lookup, but the D0 uses the same
    # files as the other Pi 5 boards. Remove this override once
    # raspberrypiWirelessFirmware ships all three -d0 files.
    (pkgs.raspberrypiWirelessFirmware.overrideAttrs (old: {
      postInstall = (old.postInstall or "") + ''
        cd "$out/lib/firmware/brcm"
        board=brcmfmac43455-sdio.raspberrypi,5-model-b
        for ext in bin txt clm_blob; do
          ln -s "$board.$ext" "$board-d0.$ext"
        done
      '';
    }))
  ];
  networking.wireless = {
    enable = true;
    # The imperative mode resets the credential file to 0664 on service start.
    extraConfig = "update_config=0";
    extraConfigFiles = [ wifiConfig ];
  };
  systemd.services.wpa_supplicant.wants = [ "waiverserv-provision.service" ];

  systemd.services.waiverserv-provision = {
    description = "Provision settings from the SD card boot partition";
    wantedBy = [ "multi-user.target" ];
    after = [ "boot-firmware.mount" ];
    requires = [ "boot-firmware.mount" ];
    before = [
      "wpa_supplicant.service"
      "sshd.service"
    ];
    serviceConfig.Type = "oneshot";
    serviceConfig.RemainAfterExit = true;
    path = [ pkgs.gnused ];
    script = ''
      set -o pipefail

      wifi_config=${wifiConfig}
      install -d -m 0755 -o root -g root /etc/wpa_supplicant
      touch "$wifi_config"
      chown root:wpa_supplicant "$wifi_config"
      chmod 0640 "$wifi_config"

      write_wifi() {
        tmp=$(mktemp "$wifi_config.XXXXXXXX")
        trap 'rm -f -- "$tmp"' EXIT
        printf 'network={\n\tssid=%s\n\t%s\n}\n' "$@" > "$tmp"
        chown root:wpa_supplicant "$tmp"
        chmod 0640 "$tmp"
        mv -fT -- "$tmp" "$wifi_config"
      }

      if [ -f /boot/firmware/wifi.txt ]; then
        ssid=$(sed -n 1p /boot/firmware/wifi.txt | tr -d '\r')
        psk=$(sed -n 2p /boot/firmware/wifi.txt | tr -d '\r')
        ssid_hex=$(printf '%s' "$ssid" | od -An -v -tx1 | tr -d ' \n')
        if [ -z "$ssid_hex" ] || [ "''${#ssid_hex}" -gt 64 ]; then
          echo 'wifi.txt: SSID must be 1–32 bytes' >&2
        elif [ -z "$psk" ]; then
          write_wifi "$ssid_hex" 'key_mgmt=NONE'
        elif hash=$(printf '%s' "$psk" | ${pkgs.python313}/bin/python3 ${derivePsk} "$ssid_hex"); then
          write_wifi "$ssid_hex" "psk=$hash"
        else
          echo 'wifi.txt: invalid Wi-Fi passphrase' >&2
        fi
      fi

      if [ -f /boot/firmware/authorized_keys ]; then
        install -d -o admin -g users -m 700 /home/admin/.ssh
        install -o admin -g users -m 600 /boot/firmware/authorized_keys /home/admin/.ssh/authorized_keys
      fi
    '';
  };
}
