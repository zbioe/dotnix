# Noctalia: bar, launcher, notifications and lock screen of the mango session.
# Its colors follow `theme`, and its dark/light toggle drives `theme` back.
{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:
let
  laptop = osConfig.dotnix.hardware.laptop.enable;
  # where am I (GeoClue, Wi-Fi based) -> ~/.config/noctalia/location.toml;
  # noctalia merges every *.toml in its config dir
  locate = pkgs.writeShellApplication {
    name = "noctalia-locate";
    runtimeInputs = [ pkgs.gawk ];
    text = ''
      out=${config.xdg.configHome}/noctalia/location.toml
      fix=$(LC_ALL=C ${pkgs.geoclue2}/libexec/geoclue-2.0/demos/where-am-i -t 20 -a 8 2>/dev/null |
        awk -F: '/Latitude/ { gsub(/[ °]/, "", $2); sub(/,/, ".", $2); lat = $2 }
                 /Longitude/ { gsub(/[ °]/, "", $2); sub(/,/, ".", $2); lon = $2 }
                 END { if (lat != "" && lon != "") print lat, lon }' || true)
      if [ -z "$fix" ]; then
        echo "noctalia-locate: no fix, keeping $out"
        exit 0
      fi
      read -r lat lon <<< "$fix"
      cat > "$out.tmp" <<EOF
      [location]
      auto_locate = false
      latitude = $lat
      longitude = $lon
      EOF
      mv "$out.tmp" "$out"
      # the same position for `theme auto` (sunrise/sunset)
      echo "$lat $lon" > ${config.xdg.stateHome}/theme/location
      ${lib.getExe config.dotnix.theme.package} auto-tick
      echo "noctalia-locate: $lat $lon"
    '';
  };

  plugins = config.dotnix.desktop.noctalia.plugins;
  # local plugins, registered by the modules that own them
  dotnixPlugins = pkgs.runCommandLocal "noctalia-plugins" { } (
    lib.concatStrings (
      lib.mapAttrsToList (name: plugin: ''
        mkdir -p $out/${name}
        cp ${plugin.src}/*.luau $out/${name}/
        cp ${
          (pkgs.formats.toml { }).generate "plugin.toml" (
            {
              id = "dotnix/${name}";
              version = "1.0.0";
              plugin_api = 26;
              author = "dotnix";
              license = "MIT";
            }
            // plugin.manifest
          )
        } $out/${name}/plugin.toml
        ${lib.concatStrings (
          lib.mapAttrsToList (file: path: "cp ${path} $out/${name}/${file}\n") plugin.files
        )}
      '') plugins
    )
  );
in
{
  options.dotnix.desktop.noctalia.enable =
    lib.mkEnableOption "noctalia: bar, launcher, notifications and lock screen";
  options.dotnix.desktop.noctalia.plugins = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          src = lib.mkOption {
            type = lib.types.path;
            description = "Folder with the plugin's .luau files.";
          };
          manifest = lib.mkOption {
            type = lib.types.attrs;
            description = "plugin.toml, without id, version, plugin_api, author and license.";
          };
          files = lib.mkOption {
            type = lib.types.attrsOf lib.types.path;
            default = { };
            description = "More files of the plugin (data its scripts read).";
          };
        };
      }
    );
    default = { };
  };

  config = lib.mkIf config.dotnix.desktop.noctalia.enable {
    systemd.user.services.noctalia-locate = {
      Unit.Description = "Locate this machine for noctalia (GeoClue)";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe locate;
      };
    };
    systemd.user.timers.noctalia-locate = {
      Unit.Description = "Locate this machine for noctalia (GeoClue)";
      Timer = {
        OnStartupSec = "30s";
        OnUnitActiveSec = "6h";
      };
      Install.WantedBy = [ "timers.target" ];
    };

    # right click on a calendar day opens the text/calendar default: Google
    # Calendar on the web (mimeapps.list stays user-managed, only this entry)
    xdg.desktopEntries.google-calendar = {
      name = "Google Calendar";
      exec = "librewolf https://calendar.google.com/calendar/r";
      icon = "office-calendar";
      categories = [
        "Office"
        "Calendar"
      ];
      mimeType = [ "text/calendar" ];
    };
    home.activation.calendarDefault = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run ${pkgs.xdg-utils}/bin/xdg-mime default google-calendar.desktop text/calendar
    '';

    programs.noctalia = {
      enable = true;
      # patched: overlays/default.nix
      package = pkgs.noctalia-shell;
      customPalettes = config.dotnix.theme.noctaliaPalettes;
      settings = {
        theme = {
          source = "custom";
          custom_palette = "nix-${config.dotnix.theme.default.name}";
          inherit (config.dotnix.theme.default) mode;
        };

        # the app icons' tint (each colorize_icons) comes from `theme icons tint`
        # (home/theme/icons)

        # everything here is declared: no first-run wizard (it shows on every
        # fresh home: the live ISO, a new install)
        shell.setup_wizard_enabled = false;

        # Activate emacs shortcuts
        shell.readline_shortcuts = true;
        # its own polkit agent: with none in the session, what asks for your
        # password (fprintd-enroll, disks, network settings) was refused unasked
        shell.polkit_agent = true;
        # its dialog (sudo-like prompts, System Update's switch) drops from the
        # bar like the control center, not floating in the middle
        shell.panel.polkit_placement = "attached";
        shell.panel.polkit_position = "auto";

        # Emacs keys too (C-n C-p C-f C-b), like GTK here: lists, the launcher,
        # tabs and menus of every noctalia surface
        keybinds = {
          up = [
            "up"
            "ctrl+p"
          ];
          down = [
            "down"
            "ctrl+n"
          ];
          left = [
            "left"
            "ctrl+b"
          ];
          right = [
            "right"
            "ctrl+f"
          ];
          validate = [
            "return"
            "enter"
            "kp_enter"
            "ctrl+m"
          ];
        };

        # its systemctl calls would broadcast over the shutdown splash
        shell.session.power = {
          reboot = "systemctl reboot --no-wall";
          shutdown = "systemctl poweroff --no-wall";
        };

        # session menu (the power button of the control center): the defaults,
        # plus the system + home switch (home/desktop/rebuild: its panel under the bar)
        shell.session.actions = [
          {
            action = "lock";
            shortcut = "1";
          }
          {
            action = "logout";
            shortcut = "2";
          }
          {
            action = "lock_and_suspend";
            shortcut = "3";
          }
          {
            action = "reboot";
            shortcut = "4";
          }
          {
            action = "shutdown";
            variant = "destructive";
            shortcut = "5";
          }
          {
            action = "command";
            command = "rebuild";
            label = "System Update";
            glyph = "package";
            shortcut = "6";
          }
          # flake updates: state, settings, apply (home/desktop/updates)
          {
            action = "command";
            command = "noctalia msg panel-open dotnix/updates:panel";
            label = "Updates";
            glyph = "refresh";
            shortcut = "7";
          }
        ];

        # generated per theme (home/theme); `theme` switches it live
        wallpaper.default.path = "${config.xdg.stateHome}/theme/current/wallpaper.png";

        bar.main = {
          position = "top";
          thickness = 36;
          reserve_space = true;
          background_opacity = 1.0;
          shadow = false;
          border_width = 0.0;
          radius = 0;
          radius_top_left = 0;
          radius_top_right = 0;
          radius_bottom_left = 0;
          radius_bottom_right = 0;
          concave_edge_corners = false;
          margin_ends = 0;
          margin_edge = 0;
          padding = 8;
          widget_spacing = 10;
          capsule = false;

          start = [
            "launcher"
            "workspaces"
          ];
          center = [ "active_window" ];
          # left to right: background apps, the machine, what you act on,
          # the connections, then time; themes and the shortcut list live in
          # the control center and on Super+/ (and the leader, Super+D)
          end = [
            "tray"
            "system" # CPU; memory, disk and the rest on hover
            "caffeine"
            "clipboard" # history (also Super+V)
            "notifications" # bell; crossed out while do not disturb is on
            "volume"
          ]
          ++ lib.optional laptop "brightness"
          ++ [
            "privacy" # only while the mic, camera or screen is captured
            "bluetooth"
            "vpn"
            "network"
            # (hidden by itself where there's no battery)
            "battery"
          ]
          # the next calendar event, near the clock (home/desktop/focus)
          ++ lib.optional config.dotnix.desktop.focus.enable "meeting"
          ++ [
            # the clock at the far right, only the control center past it
            "clock"
            "control-center"
          ];

          # the AOC turned sideways (1080 wide): the full bar doesn't fit
          monitor.aoc = {
            match = "24G4";
            start = [
              "launcher"
              "workspaces"
            ];
            center = [ "active_window" ];
            end = [
              "brightness"
              "battery"
              "clock"
            ];
          };
        };

        # toasts and OSDs on the monitor in use; app rules below (first match wins)
        notification = {
          monitors = [ ];
          follow_focused_output = true;
          group_by_app = true;
          max_visible = 5;
          filter = {
            # in the history, never a toast or a sound
            discord = {
              match = "discord";
              show_toast = false;
              play_sound = false;
            };
            # stays until dismissed, even under do not disturb
            rebuild-failed = {
              match = "rebuild";
              match_content = "failed";
              override_duration = 0;
              bypass_dnd = true;
            };
          };
        };
        osd.follow_focused_output = true;

        widget = {
          launcher = {
            custom_image = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake-white.svg";
            custom_image_colorize = true;
          };
          workspaces = {
            style = "minimal";
            # label_map (an icon per tag), font_family and font_weight come from
            # `theme icons` (home/theme/icons), in ~/.config/noctalia/icons.toml
            hide_when_empty = true;
            focused_color = "primary";
            occupied_color = "on_surface";
            urgent_color = "error";
          };
          # one stat on the bar, every other one in its tooltip
          system = {
            type = "sysmon";
            stat = "cpu_usage";
            visualization = "none";
          };
          privacy.hide_inactive = true;
          meeting.type = "dotnix/focus:next";
          # icons only (details on hover / in the panels)
          network = {
            show_label = false;
            # the vpn widget shows it
            vpn_status = "hidden";
            # nm-applet's menu (VPN, ethernet, ...), hidden from the tray below
            actions.right = "tray-menu nm-applet";
            # order of the saved Wi-Fi networks (home/desktop/wifi)
            actions.middle = "panel-toggle dotnix/wifi:priority";
          };
          volume.show_label = false;
          # a glyph, so it follows the icon pack; the percentage on a laptop
          battery = {
            show_label = laptop;
            display_mode = "glyph";
          };
          brightness.show_label = false;

          # fcitx's "us" says nothing (fixed layout); network already has its own widget
          tray.hidden = [
            "fcitx"
            "nm-applet"
          ];

          # shield lit while a VPN is up: the dotnix/vpn panel, right click toggles
          vpn.type = "dotnix/vpn:vpn";

        };

        # follows [location] (GeoClue, see noctalia-locate above)
        weather.enabled = true;
        # off: its tint makes the desktop disagree with the boot splash and
        # every themed app; on from the Monitor tab (brightness widget)
        nightlight.enabled = false;

        # lock after 10 min, screen off a minute later (caffeine pauses both)
        idle.behavior = {
          lock = {
            enabled = true;
            timeout = 600;
            action = "lock";
          };
          screen-off = {
            enabled = true;
            timeout = 660;
            action = "screen_off";
          };
        };

        # events from the accounts added in Settings -> Calendar (Google, ICS
        # links such as Proton's); credentials stay in the keyring, not here
        calendar.enabled = true;

        # frosted glass lock screen: soft blur and tint keep the NixOS logo crisp
        # while giving the widgets contrast, and DND hides notifications while locked
        lockscreen = {
          blur_intensity = 0.22;
          tint_intensity = 0.14;
          dnd = true;
          transition = [ "fade" ];
          transition_duration = 350;
        };

        # The lock screen, per output (the laptop's, the AOC turned sideways):
        # clock and date inside the NixOS snowflake's center hole, login pill
        # cleanly below the logo (never covering it), media at the bottom left
        # and power actions at the bottom right
        lockscreen_widgets =
          let
            pill = {
              background_color = "surface_container";
              background_opacity = 0.9;
              background_radius = 32.0;
            };
            at = output: cx: cy: w: h: type: settings: {
              inherit
                output
                cx
                cy
                type
                settings
                ;
              box_width = w;
              box_height = h;
              rotation = 0.0;
            };
            clock = format: font: color: {
              inherit format color;
              font_family = font;
              center_text = true;
              background = false;
              shadow = true;
            };
            icon = glyph: command: {
              inherit glyph command;
              variant = "ghost";
              background = false;
              color = "on_surface";
            };
            # placed for this output's size: without it noctalia rescales them
            # and saves its own copy, which then wins over this config
            screen =
              name: w: h:
              let
                # the wallpaper (1920x1080) scaled to cover this output, over
                # its scale on the laptop (1.111), whose sizes these are
                k = lib.max (w / 1920.0) (h / 1080.0) / 1.111;
              in
              lib.mapAttrs
                (
                  _: v:
                  v
                  // {
                    placement_width = w;
                    placement_height = h;
                  }
                )
                {
                  # below the snowflake's bottom edge (half-height 250 px on 1920x1080)
                  "lockscreen-login-box@${name}" = {
                    type = "login_box";
                    output = name;
                    cx = w / 2.0;
                    cy = h / 2.0 + 345.0 * k;
                    settings = {
                      layout = "compact";
                      background_opacity = 0.0;
                      input_opacity = 0.92;
                      input_radius = 32.0;
                      center_password_text = true;
                      show_password_reveal = true;
                      show_login_button = false;
                      show_unlock_hint = true;
                      show_keyboard_layout = true;
                    };
                  };
                  # time and date centered inside the snowflake's inner hole (99 px radius)
                  "lockscreen-clock@${name}" = at name (w / 2.0) (h / 2.0 - 16.0 * k) (180.0 * k) (64.0 * k) "clock" (
                    clock "{:%H:%M}" "Geist SemiBold" "on_surface"
                  );
                  "lockscreen-date@${name}" = at name (w / 2.0) (h / 2.0 + 34.0 * k) (170.0 * k) (22.0 * k) "clock" (
                    clock "{:%a, %d %b}" "Geist Medium" "on_surface"
                  );
                  "lockscreen-media@${name}" = at name 254.0 (h - 72.0) 460.0 96.0 "media_player" (
                    pill // { hide_when_no_media = true; }
                  );
                  "lockscreen-suspend@${name}" = at name (w - 168.0) (h - 56.0) 48.0 48.0 "button" (
                    icon "moon" "systemctl suspend"
                  );
                  "lockscreen-reboot@${name}" = at name (w - 112.0) (h - 56.0) 48.0 48.0 "button" (
                    icon "refresh" "systemctl reboot"
                  );
                  "lockscreen-poweroff@${name}" = at name (w - 56.0) (h - 56.0) 48.0 48.0 "button" (
                    icon "power" "systemctl poweroff"
                  );
                };
            widget = screen "eDP-1" 1920.0 1200.0 // screen "HDMI-A-1" 1080.0 1920.0;
          in
          {
            enabled = true;
            inherit widget;
            widget_order = lib.attrNames widget;
          };

        # the desktop monitor has no kernel backlight: DDC/CI (system/desktop)
        brightness.enable_ddcutil = true;

        # a notification at 20% and lower (critical): UPower's low level
        # (system/hardware); at 3% it shuts down
        battery.warning_threshold = 20;

        # local Nix-built plugins only; no git sources or background updates
        plugins = {
          enabled = map (name: "dotnix/${name}") (lib.attrNames plugins);
          auto_update = "none";
          source = [
            {
              name = "official";
              kind = "git";
              location = "https://github.com/noctalia-dev/official-plugins";
              enabled = false;
            }
            {
              name = "dotnix";
              kind = "path";
              location = "${dotnixPlugins}";
              enabled = true;
            }
          ];
        };

        # the theme tile, and on a laptop its power profiles (performance,
        # balanced, power saver: tlp-pd) in place of the night light
        # by use: the connections, do not disturb, staying awake
        control_center.shortcuts = map (type: { inherit type; }) [
          "wifi"
          "bluetooth"
          "notification"
          "caffeine"
          (if laptop then "power_profile" else "nightlight")
          "dotnix/theme:theme" # the home grid shows at most 6
        ];

        # the bar/settings toggle switches the whole system theme
        hooks.theme_mode_changed = "${lib.getExe config.dotnix.theme.package} noctalia-mode $NOCTALIA_THEME_MODE";
      };
    };
  };
}
