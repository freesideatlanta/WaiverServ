{ pkgs, ... }: {
  security.polkit.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "waiverserv-sync.service" &&
          action.lookup("verb") == "start" &&
          subject.user == "waiver") {
        return polkit.Result.YES;
      }
    });
  '';
  users.users.waiver = {
    isNormalUser = true;
    group = "waiver";
  };
  users.groups.waiver = { };

  services.udev.extraRules = ''
    KERNEL=="hidraw*", ATTRS{idVendor}=="06a8", ATTRS{idProduct}=="0043", GROUP="waiver", MODE="0660", SYMLINK+="topaz"
  '';
  systemd.tmpfiles.rules = [
    "d /var/lib/waiverserv 0750 waiver waiver -"
    "d /var/lib/waiverserv-sync 0700 waiver waiver -"
  ];

  systemd.services.waiverserv-sync = {
    description = "Upload signed waivers to Google Drive";
    serviceConfig = {
      Type = "oneshot";
      User = "waiver";
      ExecStart = "${pkgs.rclone}/bin/rclone copy /var/lib/waiverserv gdrive: --config /var/lib/waiverserv-sync/rclone.conf --exclude '*.tmp'";
    };
  };
  systemd.timers.waiverserv-sync = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "15min";
    };
  };
}
