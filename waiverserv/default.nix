{
  pkgs,
  lib,
  ...
}:
let
  app = (import ./build.nix pkgs).package;

  # A 4K framebuffer doesn't fit in CMA, so pick the largest mode
  # under a pixel budget, and rotate landscape panels into portrait.
  pickOutput = pkgs.writeText "waiverserv-pick-output.py" ''
    import json, os, subprocess, sys

    WLR_RANDR = "${pkgs.wlr-randr}/bin/wlr-randr"
    MAX_PIXELS = int(os.environ.get("WAIVER_MAX_PIXELS", 1920 * 1200))

    heads = json.loads(subprocess.check_output([WLR_RANDR, "--json"]))
    if not heads:
        sys.exit("no outputs connected")
    out = heads[0]

    px = lambda m: m["width"] * m["height"]
    fits = [m for m in out["modes"] if px(m) <= MAX_PIXELS]
    best = max(fits, key=px) if fits else min(out["modes"], key=px)

    # Panels report landscape modes even when physically rotated.
    transform = "270" if best["width"] > best["height"] else "180"

    subprocess.check_call(
        [WLR_RANDR, "--output", out["name"], "--on",
         "--mode", "%dx%d" % (best["width"], best["height"]),
         "--transform", transform]
        + sum([["--output", h["name"], "--off"] for h in heads[1:]], []))
  '';

  kiosk = pkgs.writeShellScript "waiverserv-kiosk" ''
    ${pkgs.python3}/bin/python3 ${pickOutput} || true
    ${app}/bin/waiverserv
    ${pkgs.sway}/bin/swaymsg exit
  '';

  swayConfig = pkgs.writeText "waiverserv-sway.conf" ''
    output * bg #000000 solid_color
    seat * hide_cursor 1
    exec ${kiosk}
  '';
in
{
  imports = [
    ../systems/raspberry-pi.nix
    ./module.nix
  ];

  networking.hostName = "waiverserv";

  # extlinux loads its own DTB, bypassing firmware overlay parameters.
  # Keep scanout buffers within the Pi 5's first GiB.
  boot.kernelParams = [ "cma=128M@0-1G" ];

  systemd.services.waiverserv-kiosk = {
    description = "WaiverServ kiosk session";
    after = [
      "systemd-user-sessions.service"
      "systemd-logind.service"
      "getty@tty1.service"
    ];
    before = [ "graphical.target" ];
    wants = [
      "dbus.socket"
      "systemd-logind.service"
    ];
    wantedBy = [ "graphical.target" ];
    conflicts = [ "getty@tty1.service" ];
    unitConfig.ConditionPathExists = "/dev/tty1";
    environment = {
      WAIVER_SAVE_DIR = "/var/lib/waiverserv";
      # GTK's Vulkan renderer segfaults instead of failing gracefully
      # when v3dv can't get CMA for a swapchain.
      GSK_RENDERER = "gl";
    };
    serviceConfig = {
      ExecStart = "${pkgs.sway}/bin/sway -c ${swayConfig}";
      User = "waiver";
      Restart = "always";
      RestartSec = 2;
      IgnoreSIGPIPE = "no";
      # replaces (a)getty on tty1, so log the user in utmp
      UtmpIdentifier = "%n";
      UtmpMode = "user";
      TTYPath = "/dev/tty1";
      TTYReset = "yes";
      TTYVHangup = "yes";
      TTYVTDisallocate = "yes";
      StandardInput = "tty-fail";
      StandardOutput = "journal";
      StandardError = "journal";
      PAMName = "waiverserv-kiosk";
    };
  };
  security.pam.services.waiverserv-kiosk.startSession = true;
  systemd.defaultUnit = "graphical.target";

  systemd.services.waiverserv-provision = {
    before = [ "waiverserv-sync.service" ];
    script = lib.mkAfter ''
      for f in rclone.conf sa-key.json; do
        if [ -f "/boot/firmware/$f" ]; then
          install -o waiver -g waiver -m 600 "/boot/firmware/$f" "/var/lib/waiverserv-sync/$f"
        fi
      done
    '';
  };
}
