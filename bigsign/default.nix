{ pkgs, lib, ... }:
let
  tokenFile = "/etc/bigsign.env";
  stateDir = "/var/lib/bigsign";
  fetchDeps = [
    "waiverserv-provision.service"
    "network-online.target"
  ];
  python = pkgs.python313.withPackages (ps: [
    ps.beautifulsoup4
    ps.discordpy
    ps.pydantic
    ps.python-dotenv
    ps.requests
  ]);
  collector = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./discord_api.py
      ./discorder.py
      ./events.py
      ./jsonolater.py
      ./models.py
      ./scraper.py
      ./visher.py
    ];
  };
  site = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./server.py
      ./freeside-sign.html
    ];
  };
  kiosk = pkgs.writeShellScript "bigsign-kiosk" ''
    set -e
    ${pkgs.curl}/bin/curl -fsS --retry 30 --retry-connrefused --retry-delay 1 --max-time 5 \
      http://localhost:8080/ >/dev/null
    exec ${pkgs.chromium}/bin/chromium --ozone-platform=wayland \
      --use-angle=gles --enable-gpu-rasterization \
      --kiosk --noerrdialogs --no-first-run --incognito 'http://localhost:8080/?portrait'
  '';
in
{
  imports = [ ../systems/raspberry-pi.nix ];

  networking.hostName = "bigsign";

  systemd.services.waiverserv-provision.script = lib.mkAfter ''
    if [ -f /boot/firmware/bigsign.env ]; then
      install -o root -g root -m 0600 /boot/firmware/bigsign.env ${tokenFile}
    fi
  '';

  systemd.services.bigsign-fetch = {
    description = "Fetch BigSign events";
    wants = fetchDeps;
    after = fetchDeps;
    unitConfig.ConditionPathExists = tokenFile;
    serviceConfig = {
      Type = "oneshot";
      User = "bigsign-fetch";
      StateDirectory = "bigsign";
      WorkingDirectory = stateDir;
      LoadCredential = "bigsign.env:${tokenFile}";
      ExecStart = "${python}/bin/python ${collector}/jsonolater.py";
    };
  };

  users.users.bigsign-fetch = {
    isSystemUser = true;
    group = "bigsign-fetch";
  };
  users.groups.bigsign-fetch = { };

  systemd.services.bigsign-server = {
    description = "Serve the BigSign kiosk";
    wantedBy = [ "multi-user.target" ];
    environment.BIGSIGN_DATA_DIR = stateDir;
    serviceConfig = {
      DynamicUser = true;
      ExecStart = "${pkgs.python3}/bin/python ${site}/server.py";
      Restart = "on-failure";
    };
  };
  networking.firewall.allowedTCPPorts = [ 8080 ];

  users.users.kiosk = {
    isNormalUser = true;
    createHome = true;
    extraGroups = [ "render" ];
  };
  services.cage = {
    enable = true;
    user = "kiosk";
    program = kiosk;
    environment.WLR_LIBINPUT_NO_DEVICES = "1";
  };
  systemd.services.cage-tty1 = {
    wants = [
      "bigsign-server.service"
      "bigsign-tv.service"
    ];
    after = [ "bigsign-server.service" ];
    serviceConfig = {
      Restart = "always";
      RestartSec = 2;
    };
    unitConfig.StartLimitIntervalSec = 0;
  };

  systemd.services.bigsign-tv = {
    description = "Activate the BigSign TV input";
    path = [ pkgs.v4l-utils ];
    unitConfig.StartLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "bigsign-tv" (builtins.readFile ./activate-tv.sh);
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 5;
      TimeoutStartSec = 30;
    };
  };

  systemd.timers.bigsign-fetch = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "1h";
    };
  };
}
