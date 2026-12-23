{ pkgs, lib, ... }:
let
  tokenFile = "/etc/bigsign.env";
  stateDir = "/var/lib/bigsign";
  fetchDeps = [
    "waiverserv-provision.service"
    "network-online.target"
  ];
  python = pkgs.python3.withPackages (ps: [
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
  # Cage draws its own pointer before Chromium receives any pointer events.
  cursorTheme = pkgs.runCommand "bigsign-cursor" { } ''
    mkdir -p "$out/default/cursors"
    ${pkgs.imagemagick}/bin/magick -size 1x1 xc:none PNG32:blank.png
    echo '24 0 0 blank.png' | ${pkgs.xcursorgen}/bin/xcursorgen - "$out/default/cursors/left_ptr"
    ln -s left_ptr "$out/default/cursors/default"
  '';
  kiosk = pkgs.writeShellScript "bigsign-kiosk" ''
    set -eo pipefail

    # Cage can start without an output. Check the compositor, not just HDMI hotplug.
    has_display() {
      ${pkgs.coreutils}/bin/timeout 5 ${pkgs.wlr-randr}/bin/wlr-randr --json |
        ${pkgs.jq}/bin/jq -e 'any(.[]; .enabled and any(.modes[]; .current))' >/dev/null
    }

    ${pkgs.curl}/bin/curl -fsS --retry 30 --retry-connrefused --retry-delay 1 --max-time 5 \
      http://localhost:8080/ >/dev/null

    until has_display; do sleep 2; done

    # Allocate through VC4 so the display can scan out Chromium's buffers directly.
    ${pkgs.chromium}/bin/chromium --ozone-platform=wayland \
      --render-node-override=/dev/dri/by-path/platform-gpu-card \
      --use-angle=gles --enable-gpu-rasterization \
      --kiosk --noerrdialogs --no-first-run --incognito 'http://localhost:8080/?portrait' &
    browser=$!
    missing_since=-1

    # Let Cage handle short HDMI dropouts. Restart the session after a sustained loss.
    while kill -0 "$browser" 2>/dev/null; do
      sleep 2
      if has_display; then
        missing_since=-1
      elif (( missing_since < 0 )); then
        missing_since=$SECONDS
      elif (( SECONDS - missing_since >= 10 )); then
        kill "$browser"
        break
      fi
    done
    wait "$browser"
  '';
in
{
  imports = [ ../systems/raspberry-pi.nix ];

  networking.hostName = "bigsign";

  # Each 4K scanout buffer needs 32 MiB within the Pi 5's first GiB.
  boot.kernelParams = [ "cma=256M@0-1G" ];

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
  # A switch otherwise starts autovt@tty1, which stops Cage even when unchanged.
  systemd.targets.getty.wants = lib.mkForce [ ];
  services.cage = {
    enable = true;
    restartIfChanged = true;
    user = "kiosk";
    program = kiosk;
    environment.WLR_LIBINPUT_NO_DEVICES = "1";
    # PAM replaces the service's XCURSOR_PATH when it opens the kiosk session.
    package = pkgs.writeShellScriptBin "cage" ''
      export XCURSOR_PATH=${cursorTheme}
      exec ${pkgs.cage}/bin/cage "$@"
    '';
  };
  systemd.services.cage-tty1 = {
    restartTriggers = [ site ];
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
      ExecStart = "${pkgs.bash}/bin/bash ${./activate-tv.sh} --monitor";
      Restart = "always";
      RestartSec = 5;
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
