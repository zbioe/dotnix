# Do not disturb by itself while it makes sense: a fullscreen window, the
# screen shared or recorded through the portal (Meet, Teams, OBS...) and a
# calendar event with a call link; the bar says when the next one starts.
# It never undoes yours: DND already on stays on, and turned off by hand it
# stays off until the next reason starts.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotnix.desktop.focus;
  mmsg = "${config.wayland.windowManager.mango.package}/bin/mmsg";

  # focus-dnd add|del REASON: DND goes on with the first reason (when off),
  # and off with the last one, only if it was turned on here
  focusDnd = pkgs.writeShellApplication {
    name = "focus-dnd";
    runtimeInputs = with pkgs; [
      coreutils
      util-linux # flock
    ];
    text = ''
      case "$#:''${1:-}" in
        2:add | 2:del) ;;
        *)
          echo "usage: focus-dnd add|del REASON" >&2
          exit 2
          ;;
      esac
      dir=''${XDG_RUNTIME_DIR:?}/focus-dnd
      mkdir -p "$dir/reasons"
      exec 9> "$dir/lock"
      flock 9

      count() { find "$dir/reasons" -type f | wc -l; }
      before=$(count)
      if [ "$1" = add ]; then
        touch "$dir/reasons/$2"
      else
        rm -f "$dir/reasons/$2"
      fi
      after=$(count)

      if [ "$before" -eq 0 ] && [ "$after" -gt 0 ]; then
        if [ "$(noctalia msg notification-dnd-status)" = off ]; then
          noctalia msg notification-dnd-set on
          touch "$dir/auto"
        fi
      elif [ "$after" -eq 0 ] && [ -e "$dir/auto" ]; then
        rm -f "$dir/auto"
        noctalia msg notification-dnd-set off
      fi
    '';
  };

  # the reasons mango and PipeWire report: the focused window fullscreen, a
  # portal screencast stream (xdg-desktop-portal-wlr's nodes) alive
  focusWatch = pkgs.writeShellApplication {
    name = "focus-watch";
    runtimeInputs = [
      focusDnd
      pkgs.jq
      pkgs.pipewire
    ];
    text = ''
      focus-dnd del fullscreen
      focus-dnd del screencast

      fullscreen() {
        local was=false
        ${mmsg} watch focusing-client | jq --unbuffered -r '.is_fullscreen // false' |
          while read -r now; do
            [ "$now" = "$was" ] && continue
            if [ "$now" = true ]; then focus-dnd add fullscreen; else focus-dnd del fullscreen; fi
            was=$now
          done
      }

      screencast() {
        declare -A streams=()
        pw-dump --monitor --no-colors | jq --unbuffered -r '
          .[] | if .info == null then "del \(.id)"
          elif .type == "PipeWire:Interface:Node"
            and .info.props["media.class"] == "Video/Source"
            and ((.info.props["node.name"] // "") | test("^xdpw")) then "add \(.id)"
          else empty end' |
          while read -r op id; do
            before=''${#streams[@]}
            if [ "$op" = add ]; then streams[$id]=1; else unset "streams[$id]"; fi
            after=''${#streams[@]}
            if [ "$before" -eq 0 ] && [ "$after" -gt 0 ]; then focus-dnd add screencast; fi
            if [ "$before" -gt 0 ] && [ "$after" -eq 0 ]; then focus-dnd del screencast; fi
          done
      }

      fullscreen &
      screencast &
      # either stream ending is a failure: systemd starts both again
      wait -n
      exit 1
    '';
  };
in
{
  options.dotnix.desktop.focus = {
    enable = lib.mkEnableOption ''
      do not disturb by itself: fullscreen, screen sharing or recording, and
      calendar events with a call link; the next event in the bar
    '';
    meetingLead = lib.mkOption {
      type = lib.types.ints.positive;
      default = 15;
      description = "Minutes before an event the bar starts showing it.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ focusDnd ];

    systemd.user.services.focus-watch = {
      Unit = {
        Description = "Do not disturb while fullscreen or sharing the screen";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = lib.getExe focusWatch;
        # the reasons it held go with it
        ExecStopPost = [
          "${lib.getExe focusDnd} del fullscreen"
          "${lib.getExe focusDnd} del screencast"
        ];
        Restart = "always";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    dotnix.desktop.noctalia.plugins.focus = {
      src = ./plugin;
      manifest = {
        name = "Focus";
        icon = "calendar-event";
        description = "The next calendar event in the bar; do not disturb during calls.";
        # noctalia.calendarEvents (37)
        plugin_api = 37;
        widget = [
          {
            id = "next";
            entry = "next.luau";
          }
        ];
      };
      files."focus.json" = (pkgs.formats.json { }).generate "focus.json" {
        dnd = lib.getExe focusDnd;
        leadMinutes = cfg.meetingLead;
      };
    };
  };
}
