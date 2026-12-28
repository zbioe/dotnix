# `flake-updates`: keeps the flake's inputs current (notify, ready or auto),
# always from a copy of the flake; only Apply writes the new flake.lock.
{
  osConfig,
  config,
  lib,
  pkgs,
  ...
}:
let
  flakeUpdates = pkgs.writeShellApplication {
    name = "flake-updates";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gawk
      gnused
      git
      gnutar
      hostname
      jq
      libnotify
      nix
      systemd
      util-linux # flock
    ];
    text = ''
      flake=''${NH_FLAKE:-$HOME/dotnix}
      host=$(hostname -s)
      state=${config.xdg.stateHome}/flake-updates
      stage=$state/flake
      mkdir -p "$state"

      # settings (written by `set` only, so sourcing them is safe)
      enabled=on notify=on mode=ready interval=weekly hold=""
      # shellcheck disable=SC1091
      [ -f "$state/config" ] && . "$state/config"

      save() {
        printf 'enabled=%s\nnotify=%s\nmode=%s\ninterval=%s\nhold=%q\n' \
          "$enabled" "$notify" "$mode" "$interval" "$hold" > "$state/config.tmp"
        mv "$state/config.tmp" "$state/config"
      }

      say() { echo "$*"; echo "$(date '+%F %T') $*" >> "$state/history.log"; }
      notify_send() {
        [ "$notify" = on ] || return 0
        timeout 30m notify-send -a flake-updates -i system-software-update "$@" || true
      }
      panel() { noctalia msg panel-open dotnix/updates:panel >/dev/null 2>&1 || true; }

      # "name<TAB>old date<TAB>new date<TAB>days" for every input that moved
      changes() {
        jq -r --slurpfile new "$2" '
          def day: strftime("%Y-%m-%d");
          def version: (.url // "" | capture("_(?<v>[0-9.]+)_amd64") | .v) // "older";
          .nodes as $old | $new[0].nodes as $n
          | $old.root.inputs | to_entries[]
          | (.value | if type == "array" then empty else . end) as $node
          | $old[$node].locked as $o | $n[$node].locked as $l
          # files (proton-pass) have no date: their version, from the URL
          | if $o.lastModified != null then
              select($o.lastModified != $l.lastModified)
              | [ .key, ($o.lastModified | day), ($l.lastModified | day),
                  ((($l.lastModified - $o.lastModified) / 86400) | floor) ]
            else
              select($o.narHash != $l.narHash) | [ .key, ($o | version), ($l | version), 0 ]
            end
          | @tsv' "$1"
      }
      pretty() {
        awk -F'\t' '$4 == 0 { printf "%-18s %s → %s\n", $1, $2, $3; next }
          { printf "%-18s %s → %s (+%s days)\n", $1, $2, $3, $4 }' "$1"
      }
      inputs() { jq -r '.nodes.root.inputs | keys[]' "$flake/flake.lock"; }

      # inputs locked to one version's URL (proton-pass): moved in the staged
      # flake.nix to the newest stable one, so `nix flake update` locks it
      newest_versions() {
        case " $hold " in *" proton-pass "*) return 0 ;; esac
        local url
        url=$(curl -sf https://proton.me/download/PassDesktop/linux/x64/version.json |
          jq -r '[.Releases[] | select(.CategoryName == "Stable")][0].File[].Url | select(endswith("_amd64.deb"))') || return 0
        [[ $url =~ ^https://proton\.me/download/pass/linux/proton-pass_[0-9.]+_amd64\.deb$ ]] || return 0
        sed -i -E "s|https://proton\.me/download/pass/linux/proton-pass_[0-9.]+_amd64\.deb|$url|" "$stage/flake.nix"
      }

      check() {
        [ -f "$flake/flake.lock" ] || { echo "no flake.lock in $flake"; return 1; }
        echo checking > "$state/phase"
        trap 'rm -f "$state/phase"' RETURN
        date +%s > "$state/last-check"
        # a build that can't be applied any more only kept a second system in
        # the store
        [ -e "$state/ready" ] || rm -f "$state/system" "$state/home"

        # the flake as it is now (tracked and new files, no .git), newest
        # inputs except the ones on hold
        rm -rf "$stage"
        mkdir -p "$stage"
        git -C "$flake" ls-files -co --exclude-standard -z | tar -C "$flake" --null -T - -cf - | tar -C "$stage" -xf -
        sha256sum "$stage/flake.nix" "$stage/flake.lock" | cut -d' ' -f1 > "$state/base"

        # one input that doesn't build (a patch of ours that no longer applies)
        # is held back and the rest tried again: it doesn't stop them all
        local hold=$hold held="" outcome=failed bad names=""
        while [ "$outcome" = failed ]; do
          outcome=built
          attempt "''${1:-}"
          [ "$outcome" = failed ] || break
          # shellcheck disable=SC2046
          if bad=$(culprit "$state/build.log" $(cut -f1 "$state/changes")); then
            say "held back: $bad does not build"
            hold="$hold $bad" held="$held $bad"
          else
            rm -f "$state/ready" "$state/system" "$state/home"
            echo failed > "$state/result"
            say "does not build: $names (log: flake-updates log)"
            if [ "''${1:-}" = --background ] && ! cmp -s "$stage/flake.lock" "$state/failed.lock" 2>/dev/null; then
              cp "$stage/flake.lock" "$state/failed.lock"
              if [ "$(notify_send -A show="Details" "Updates are stuck" \
                "The newest inputs don't build: nothing updates until that's fixed")" = show ]; then panel; fi
            fi
            break
          fi
        done
      }

      # the staged flake with the newest of the inputs not on hold, built;
      # outcome=failed when it doesn't build
      attempt() {
        local update=() kernel action i
        cp "$flake/flake.nix" "$flake/flake.lock" "$stage/"
        newest_versions
        for i in $(inputs); do
          case " $hold " in *" $i "*) ;; *) update+=("$i") ;; esac
        done
        if ! nix flake update --flake "path:$stage" "''${update[@]}" 2>"$state/update.log"; then
          say "could not check (offline?)"
          echo offline > "$state/result"
          return 0
        fi
        changes "$flake/flake.lock" "$stage/flake.lock" > "$state/changes"
        if [ ! -s "$state/changes" ]; then
          say "up to date''${held:+ (held back:$held)}"
          echo up-to-date > "$state/result"
          rm -f "$state/ready" "$state/system" "$state/home"
          return 0
        fi
        pretty "$state/changes"
        names=$(cut -f1 "$state/changes" | paste -sd, - | sed 's/,/, /g')

        if [ "$mode" = notify ]; then
          echo available > "$state/result"
          if ! cmp -s "$stage/flake.lock" "$state/announced.lock" 2>/dev/null; then
            cp "$stage/flake.lock" "$state/announced.lock"
            say "available: $names"
            [ "''${1:-}" = --background ] && action=$(notify_send -A show="Show" "Flake updates available" "$names") &&
              [ "$action" = show ] && panel
          fi
          return 0
        fi

        # built and offered already
        if cmp -s "$stage/flake.lock" "$state/ready.lock" 2>/dev/null && cmp -s "$state/base" "$state/ready.base" && [ -e "$state/ready" ]; then
          echo ready > "$state/result"
          echo "ready: flake-updates apply"
          return 0
        fi

        # a host on the fast kernel (system/core/boot.nix) takes it from
        # zbioe.cachix.org, built by the kernel workflow: no compiling it here
        if [ "$(nix eval "path:$stage#nixosConfigurations.$host.config.dotnix.core.boot.fastKernel.enable" 2>/dev/null)" = true ]; then
          kernel=$(nix eval --raw "path:$stage#nixosConfigurations.$host.config.system.modulesTree.outPath" 2>>"$state/update.log")
          if ! nix path-info --store https://zbioe.cachix.org "$kernel" >/dev/null 2>&1; then
            say "waiting for CI to build the kernel ($kernel)"
            echo waiting-kernel > "$state/result"
            return 0
          fi
        fi

        echo building > "$state/phase"
        echo "building $host with them..."
        if nix build --out-link "$state/system" "path:$stage#nixosConfigurations.$host.config.system.build.toplevel" \
          > "$state/build.log" 2>&1 &&
          nix build --out-link "$state/home" "path:$stage#homeConfigurations.$host.activationPackage" \
          >> "$state/build.log" 2>&1; then
          # deprecations and the like: fine today, errors in a later release
          grep -E "evaluation warning|^warning:|trace: warning" "$state/build.log" |
            grep -v "Git tree .* is dirty" | sed -E 's/^(evaluation warning|warning|trace: warning): ?//' |
            sort -u > "$state/warnings" || true
          for i in $held; do
            echo "$i held back: its newest version does not build" >> "$state/warnings"
          done
          cp "$stage/flake.lock" "$state/ready.lock"
          cp "$stage/flake.nix" "$state/ready.flake.nix"
          cp "$state/base" "$state/ready.base"
          nix store diff-closures /run/current-system "$state/system" > "$state/diff" || rm -f "$state/diff"
          date +%F > "$state/ready"
          echo ready > "$state/result"
          say "ready: $names''${held:+ (held back:$held)}"
          if [ "$mode" = auto ]; then
            apply --auto
          elif [ "''${1:-}" = --background ]; then
            action=$(notify_send -A apply="Apply" -A show="Details" "Update ready" \
              "Built: $names''${held:+. Held back, does not build:$held}")
            case "$action" in
              apply) apply ;;
              show) panel ;;
            esac
          fi
        else
          outcome=failed
        fi
      }

      ${builtins.readFile ./culprit.sh}
      ${builtins.readFile ./apply.sh}

      status_json() {
        local last=0 result=none phase=idle
        [ -f "$state/last-check" ] && last=$(cat "$state/last-check")
        [ -f "$state/result" ] && result=$(cat "$state/result")
        # a built update waiting is "ready", whatever the last check said
        if [ -e "$state/ready" ] && [ "$result" != applying ]; then result=ready; fi
        [ -f "$state/phase" ] && phase=$(cat "$state/phase")
        jq -n --arg enabled "$enabled" --arg notify "$notify" --arg mode "$mode" \
          --arg interval "$interval" --arg hold "$hold" --arg result "$result" \
          --arg phase "$phase" --argjson last "$last" \
          --arg inputs "$(inputs | paste -sd' ' -)" \
          --rawfile changes <(cat "$state/changes" 2>/dev/null || true) \
          --rawfile warnings <(cat "$state/warnings" 2>/dev/null || true) '{
            enabled: ($enabled == "on"), notify: ($notify == "on"), mode: $mode,
            interval: $interval, hold: ($hold | split(" ") | map(select(. != ""))),
            inputs: ($inputs | split(" ") | map(select(. != ""))),
            result: $result, phase: $phase, lastCheck: $last,
            warnings: ($warnings | split("\n") | map(select(. != ""))),
            changes: ($changes | split("\n") | map(select(. != "") | split("\t")
              | { name: .[0], from: .[1], to: .[2], days: (.[3] | tonumber) }))
          }'
      }

      # the hourly timer: a check when one is due
      due() {
        [ "$enabled" = on ] || return 1
        local last=0 every
        [ -f "$state/last-check" ] && last=$(cat "$state/last-check")
        case $interval in
          daily) every=86400 ;;
          monthly) every=2592000 ;;
          *) every=604800 ;;
        esac
        [ $(($(date +%s) - last)) -ge "$every" ]
      }

      case "''${1:-check}" in
        check|--timer|apply)
          exec 9>"$state/lock"
          flock -n 9 || { echo "update already running"; exit 1; }
          ;;
      esac
      case "''${1:-check}" in
        diff) cat "$state/diff" ;;
        check) check ;;
        --timer) if due; then check --background; fi ;;
        apply) apply ;;
        status)
          if [ "''${2:-}" = --json ]; then status_json; else
            echo "enabled $enabled · notify $notify · mode $mode · every $interval · hold: ''${hold:-none}"
            echo "last: $(cat "$state/result" 2>/dev/null || echo never)$([ -f "$state/last-check" ] && date -d "@$(cat "$state/last-check")" '+ (%F %R)')"
            [ -s "$state/changes" ] && pretty "$state/changes"
          fi
          ;;
        set)
          key=''${2:?usage: flake-updates set KEY VALUE}
          value=''${3-}
          case "$key=$value" in
            enabled=on | enabled=off) enabled=$value ;;
            notify=on | notify=off) notify=$value ;;
            mode=notify | mode=ready | mode=auto) mode=$value ;;
            interval=daily | interval=weekly | interval=monthly) interval=$value ;;
            hold=*) hold=$value ;;
            *)
              echo "unknown: $key=$value"
              exit 1
              ;;
          esac
          save
          ;;
        log)
          tail -n 40 "$state/history.log" 2>/dev/null
          if [ -s "$state/warnings" ]; then
            echo "--- warnings of the last build (to fix before they become errors)"
            cat "$state/warnings"
          fi
          if [ "$(cat "$state/result" 2>/dev/null)" = activation-failed ]; then
            tail -n 60 "$state/apply.log"
          fi
          if [ "$(cat "$state/result" 2>/dev/null)" = failed ]; then
            echo "--- build"
            tail -n 60 "$state/build.log"
          fi
          ;;
        *)
          echo "usage: flake-updates [check | apply | diff | status [--json] | set KEY VALUE | log]"
          exit 1
          ;;
      esac
    '';
  };
in
{
  options.dotnix.desktop.updates.enable = lib.mkEnableOption "`flake-updates`" // {
    default = osConfig.dotnix.core.updates.enable;
  };

  config = lib.mkIf config.dotnix.desktop.updates.enable {
    home.packages = [ flakeUpdates ];

    systemd.user.services.flake-updates = {
      Unit.Description = "Keep the flake's inputs current (see flake-updates status)";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe flakeUpdates} --timer";
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };
    # hourly look; the interval in the settings decides when a check is due
    systemd.user.timers.flake-updates = {
      Unit.Description = "Flake update check, when due";
      Timer = {
        OnStartupSec = "15min";
        OnUnitActiveSec = "1h";
      };
      Install.WantedBy = [ "timers.target" ];
    };

    xdg.desktopEntries.flake-updates = {
      name = "Updates";
      comment = "Flake updates: settings, check and apply";
      exec = "noctalia msg panel-toggle dotnix/updates:panel";
      icon = "system-software-update";
      terminal = false;
      categories = [ "System" ];
    };

    dotnix.desktop.noctalia.plugins.updates = {
      src = ./plugin;
      manifest = {
        name = "Updates";
        icon = "package";
        description = "Settings and state of the dotnix `flake-updates` command.";
        panel = [
          {
            id = "panel";
            entry = "panel.luau";
            width = 440;
            height = 680;
            placement = "attached";
            position = "auto";
          }
        ];
      };
      files."updates.json" = (pkgs.formats.json { }).generate "updates.json" {
        command = "${config.home.profileDirectory}/bin/flake-updates";
      };
    };
  };
}
