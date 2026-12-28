# A notification when the disk fills up, once per level: a full one breaks
# whatever is writing first (2026-12-27: 99.7%, and Docker was what noticed)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotnix.desktop.diskAlert;
  alert = pkgs.writeShellApplication {
    name = "disk-alert";
    runtimeInputs = with pkgs; [
      coreutils
      libnotify
    ];
    text = ''
      state=${config.xdg.stateHome}/disk-alert
      read -r used free < <(df --output=pcent,avail -BG "$HOME" | tail -n1 | tr -d '%G')
      last=$(cat "$state" 2>/dev/null || echo 0)

      level=0
      for l in ${toString (lib.sort lib.lessThan cfg.levels)}; do
        if [ "$used" -ge "$l" ]; then level=$l; fi
      done

      if [ "$level" -gt "$last" ]; then
        urgency=normal
        if [ "$level" -ge 90 ]; then urgency=critical; fi
        notify-send -a disk-alert -u "$urgency" -i drive-harddisk "Disk $used% full" \
          "$free GB left. What usually grows: Docker, VM disks and the snapshots that hold their old blocks"
      # 3 points under the level before it can warn about it again
      elif [ "$level" -lt "$last" ] && [ "$used" -gt $((last - 3)) ]; then
        level=$last
      fi
      echo "$level" > "$state"
    '';
  };
in
{
  options.dotnix.desktop.diskAlert = {
    enable = lib.mkEnableOption "a notification when the disk fills up";
    levels = lib.mkOption {
      type = lib.types.listOf (lib.types.ints.between 1 99);
      default = [
        80
        90
        95
      ];
      description = "Percentages of the disk in use that notify (critical from 90).";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.user.services.disk-alert = {
      Unit.Description = "Notify when the disk fills up";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe alert;
      };
    };
    systemd.user.timers.disk-alert = {
      Unit.Description = "Notify when the disk fills up";
      Timer = {
        OnStartupSec = "2min";
        OnUnitActiveSec = "15min";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
