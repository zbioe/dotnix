# `rebuild`: the system built as you, switched after the shell's polkit
# dialog (fingerprint or password; dotnix-switch, system/desktop/rebuild.nix),
# then the home; in the background, with its progress and log in a panel
# under the bar (./plugin) and a notification at the end. `rebuild --here`
# runs in the terminal.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  # a snapshot of /home before switching (system/storage/snapshots.nix;
  # /persist's is dotnix-switch's); one that fails does not stop the update
  snapshot = pkgs.writeShellScript "rebuild-snapshot" ''
    [ -e /etc/snapper/configs/home ] || exit 0
    echo "snapshot of /home before the switch"
    ${lib.getExe pkgs.snapper} -c home create -c number -d "before rebuild" || true
  '';

  # a host on the fast kernel (system/core/boot.nix) takes it from
  # zbioe.cachix.org, built by the kernel workflow: stop rather than spend an
  # hour compiling it here
  kernelCached = pkgs.writeShellScript "rebuild-kernel-cached" ''
    flake=$1 host=$2
    [ "$(nix eval "$flake#nixosConfigurations.$host.config.dotnix.core.boot.fastKernel.enable" 2>/dev/null)" = true ] || exit 0
    kernel=$(nix eval --raw "$flake#nixosConfigurations.$host.config.system.modulesTree.outPath")
    nix path-info "$kernel" >/dev/null 2>&1 && exit 0
    nix path-info --store https://zbioe.cachix.org "$kernel" >/dev/null 2>&1 && exit 0
    echo "the kernel isn't on zbioe.cachix.org yet: wait for the kernel workflow (gh run list -w kernel)" >&2
    exit 1
  '';

  # the system switch: one polkit authentication, in the shell's dialog
  # (pkexec wants a $SHELL listed in /etc/shells)
  activate = pkgs.writeShellScript "rebuild-activate" ''
    system=$(readlink -f "$1")
    echo "switching to $system (authenticate in the dialog)"
    SHELL=/run/current-system/sw/bin/bash exec /run/wrappers/bin/pkexec /run/current-system/sw/bin/dotnix-switch "$system"
  '';

  panel = "dotnix/rebuild:panel";

  rebuild = pkgs.writeShellApplication {
    name = "rebuild";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gnused
      util-linux # flock, script
      libnotify
      hostname
      systemd
      wl-clipboard
    ];
    text = ''
      state=${config.xdg.stateHome}/rebuild
      log=$state/last.log
      unit=dotnix-rebuild
      # how long a notification waits for its button (the daemon may never
      # report it closed)
      wait=15m
      flake=''${NH_FLAKE:-$HOME/dotnix}
      host=$(hostname -s)
      steps="nh os build -H $host --out-link $state/system && ${snapshot} && ${activate} $state/system && nh home switch -c $host"

      # without terminal control sequences (colors; the palette `theme apply`
      # sends to every terminal), lines redrawn with \r or erase-line (only
      # their last state) and script(1)'s start/end lines
      plain() {
        sed -E -e '/^Script .*\[COMMAND/d' \
          -e 's/\x1b\][^\x07\x1b]*(\x07|\x1b\\)//g' \
          -e 's/\r$//' -e 's/^.*(\r|\x1b\[2K)//' \
          -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' \
          -e 's/[\x00-\x08\x0b-\x1f\x7f]//g' "$log"
      }

      # the job itself (systemd user unit $unit)
      run() {
        export NH_FLAKE=$flake
        local start took ok=0
        start=$(date +%s)
        echo "running" > "$state/status"
        rm -f "$state/result"
        # a pty for nh
        if ${kernelCached} "$flake" "$host" >"$log" 2>&1 &&
          script -qefac "$steps" "$log" </dev/null >/dev/null; then
          ok=1
        fi
        took=$(( $(date +%s) - start ))
        ${lib.optionalString config.dotnix.desktop.activity.enable ''
          # into ActivityWatch (home/desktop/activity): the Rebuilds panel
          curl -sf -m 3 -X POST -H 'Content-Type: application/json' \
            -d "[{\"timestamp\":\"$(date -u -d "@$start" +%FT%TZ)\",\"duration\":$took,\"data\":{\"kind\":\"rebuild\",\"ok\":$ok}}]" \
            "http://127.0.0.1:5600/api/0/buckets/aw-watcher-events_$host/events" >/dev/null || true
        ''}
        took="$((took / 60))min $((took % 60))s"
        echo "$ok $took" > "$state/result"
        echo "done" > "$state/status"
        # the result in a unit of its own: this one ends with nh, so a new
        # update can start while the notification is still open
        systemd-run --user --quiet --collect --unit="$unit-result-$(date +%s)" \
          "$0" --result "$ok" "$took"
      }

      # the result: replaces the "Updating system" notification; on failure
      # the panel opens with the log
      result() {
        local ok=$1 took=$2 replace=() action
        if [ -s "$state/notification" ]; then replace=(-r "$(cat "$state/notification")"); fi
        if [ "$ok" = 1 ]; then
          action=$(timeout "$wait" notify-send -a rebuild "''${replace[@]}" -i system-software-update -A log="Show log" \
            "System updated" "nh os + home switch in $took") || true
          if [ "$action" = log ]; then noctalia msg panel-open ${panel}; fi
        else
          noctalia msg panel-open ${panel} || true
          notify-send -a rebuild "''${replace[@]}" -u critical -i dialog-error "System update failed" "after $took · log: $log"
        fi
      }

      # foreground, in this terminal
      here() {
        exec 9>"''${XDG_RUNTIME_DIR:-/tmp}/rebuild.lock"
        if ! flock -n 9 || running; then
          echo "rebuild: already running"
          exit 1
        fi
        export NH_FLAKE=$flake
        if ${kernelCached} "$flake" "$host" && script -qefc "$steps" "$log"; then
          printf '\n\033[1;32m✔ system and home switched\033[0m\n'
        else
          printf '\n\033[1;31m✘ failed\033[0m · log: %s\n' "$log"
          exit 1
        fi
      }

      # a notification with a "Show progress" button (its id kept, so the
      # result can replace it)
      notify_running() {
        timeout "$wait" notify-send -a rebuild -p -i system-software-update -A progress="Show progress" "$1" "$2" |
          {
            read -r id && echo "$id" > "$state/notification"
            read -r action || true
            if [ "$action" = progress ]; then noctalia msg panel-open ${panel}; fi
          }
      }

      # an update is running: its unit is up and it has not reached "done"
      # (a unit left over after nh finished is stopped instead)
      running() {
        systemctl --user is-active --quiet "$unit" || return 1
        if [ "$(cat "$state/status" 2>/dev/null)" = running ]; then return 0; fi
        systemctl --user stop "$unit" || true
        return 1
      }

      # background: the job in its own unit (it outlives the session's
      # restarts during the switch), and the notification to follow it
      start() {
        if running; then
          notify_running "System update already running" "nh os + home switch"
          exit 0
        fi
        : > "$log"
        rm -f "$state/notification"
        systemd-run --user --quiet --collect --unit="$unit" \
          --setenv=NH_FLAKE="$flake" "$(command -v rebuild)" --run
        notify_running "Updating system" "built as you, then the dialog asks to switch"
      }

      mkdir -p "$state"
      case "''${1:-}" in
        --run) run ;;
        --result) result "$2" "$3" ;;
        --here) here ;;
        # the panel's: the plain log's last lines, the state, all of it
        --tail) plain | tail -n "''${2:-200}" ;;
        --state) echo "$(cat "$state/status" 2>/dev/null || echo idle) $(cat "$state/result" 2>/dev/null)" ;;
        --plain) plain ;;
        --copy) plain | wl-copy ;;
        --cancel) systemctl --user stop "$unit" ;;
        --progress | --show) noctalia msg panel-open ${panel} ;;
        "") start ;;
        *)
          echo "usage: rebuild [--here | --progress | --show]"
          exit 1
          ;;
      esac
    '';
  };
in
{
  options.dotnix.desktop.rebuild.enable =
    lib.mkEnableOption "`rebuild`: system and home switch in the background";

  config = lib.mkIf config.dotnix.desktop.rebuild.enable {
    assertions = [
      {
        assertion = osConfig.dotnix.desktop.rebuild.enable or false;
        message = "dotnix.desktop.rebuild (home) switches through dotnix-switch: enable dotnix.desktop.rebuild on the system too";
      }
    ];

    home.packages = [ rebuild ];

    xdg.desktopEntries.rebuild = {
      name = "System Update";
      comment = "Build the system and home, switch after one authentication";
      exec = "rebuild";
      icon = "system-software-update";
      terminal = false;
      categories = [ "System" ];
    };

    dotnix.desktop.noctalia.plugins.rebuild = {
      src = ./plugin;
      manifest = {
        name = "System Update";
        icon = "package";
        description = "The rebuild's progress and log.";
        # scroll revealKey (33)
        plugin_api = 33;
        panel = [
          {
            id = "panel";
            entry = "panel.luau";
            width = 880;
            height = 560;
            placement = "attached";
            position = "auto";
          }
        ];
      };
      files."rebuild.json" = (pkgs.formats.json { }).generate "rebuild.json" {
        command = lib.getExe rebuild;
      };
    };
  };
}
