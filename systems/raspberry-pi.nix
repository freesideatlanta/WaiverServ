{
  pkgs,
  lib,
  modulesPath,
  ...
}:
{
  imports = [ "${modulesPath}/installer/sd-card/sd-image-aarch64.nix" ];

  disabledModules = [ "profiles/base.nix" ];
  system.stateVersion = "26.11";

  sdImage.populateFirmwareCommands = lib.mkAfter ''
    chmod +w firmware/config.txt
    printf '\n[all]\ndtoverlay=vc4-kms-v3d\n' >> firmware/config.txt
  '';

  # extlinux boots the kernel's own dtbs (FDTDIR), so config.txt
  # overlay params like cma-512 never reach the kernel -- CMA has to
  # come from the command line. 64 MiB (the default) is not enough
  # for double-buffered scanout at anything above 1080p.
  boot.kernelParams = [ "cma=128M" ];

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
  hardware.firmware = [ pkgs.raspberrypiWirelessFirmware ];
  networking.wireless.enable = true;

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
    script = ''
      if [ -f /boot/firmware/wifi.txt ]; then
        ssid=$(${pkgs.gnused}/bin/sed -n 1p /boot/firmware/wifi.txt | ${pkgs.coreutils}/bin/tr -d '\r')
        psk=$(${pkgs.gnused}/bin/sed -n 2p /boot/firmware/wifi.txt | ${pkgs.coreutils}/bin/tr -d '\r')
        mkdir -p /etc/wpa_supplicant
        if [ -n "$psk" ]; then
          ${pkgs.wpa_supplicant}/bin/wpa_passphrase "$ssid" "$psk" > /etc/wpa_supplicant/imperative.conf
        else
          printf 'network={\n\tssid="%s"\n\tkey_mgmt=NONE\n}\n' "$ssid" > /etc/wpa_supplicant/imperative.conf
        fi
        chmod 600 /etc/wpa_supplicant/imperative.conf
      fi

      if [ -f /boot/firmware/authorized_keys ]; then
        install -d -o admin -g users -m 700 /home/admin/.ssh
        install -o admin -g users -m 600 /boot/firmware/authorized_keys /home/admin/.ssh/authorized_keys
      fi
    '';
  };
}
