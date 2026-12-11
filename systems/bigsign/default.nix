{ pkgs, lib, ... }:
let
  tokenFile = "/etc/bigsign.env";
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
in
{
  imports = [ ../raspberry-pi.nix ];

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
      DynamicUser = true;
      StateDirectory = "bigsign";
      WorkingDirectory = "/var/lib/bigsign";
      LoadCredential = "bigsign.env:${tokenFile}";
      ExecStart = "${python}/bin/python ${collector}/jsonolater.py";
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
