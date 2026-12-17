# One way into everything: the leader menu (Super+D, a key per action, menus
# nested, the panel says which), the launcher's providers for what isn't an
# app (/do actions, also in the plain search; /bt devices; /f files; /run
# commands) and what a screen capture can become (text, a QR code's content,
# a file on the phone). An extra: every bind of mango stays as it is.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotnix.desktop.command;
  mmsg = "${config.wayland.windowManager.mango.package}/bin/mmsg";
  msg = "noctalia msg";

  # what a mango bind does, as a shell command: the leader runs the very same
  bindCmd =
    combo:
    let
      bind = lib.findFirst (
        k: k.key == combo
      ) (throw "command: no mango bind ${combo}") config.dotnix.desktop.mango.keys;
      spawned = builtins.match "spawn(_shell)?,(.*)" bind.action;
    in
    if spawned != null then builtins.elemAt spawned 1 else "${mmsg} dispatch ${bind.action}";

  # an area of the screen, then: its QR code's content to the clipboard
  captureQr = pkgs.writeShellApplication {
    name = "capture-qr";
    runtimeInputs = with pkgs; [
      grim
      slurp
      zbar
      wl-clipboard
      libnotify
    ];
    text = ''
      area=$(slurp)
      if ! code=$(grim -g "$area" - | zbarimg --quiet --raw -); then
        notify-send -a capture -i dialog-error "No QR code in that area"
        exit 1
      fi
      printf '%s' "$code" | wl-copy
      notify-send -a capture -i edit-copy "QR code copied" "$code"
    '';
  };

  # an area of the screen, then: the picture on the phone (KDE Connect)
  capturePhone = pkgs.writeShellApplication {
    name = "capture-phone";
    runtimeInputs = with pkgs; [
      grim
      slurp
      coreutils
      libnotify
      kdePackages.kdeconnect-kde
    ];
    text = ''
      device=$(kdeconnect-cli --list-available --id-only 2>/dev/null | head -n1)
      if [ -z "$device" ]; then
        notify-send -a capture -i dialog-error "No phone reachable" "KDE Connect sees no paired device"
        exit 1
      fi
      area=$(slurp)
      file=''${XDG_RUNTIME_DIR:-/tmp}/capture-$(date +%Y%m%d-%H%M%S).png
      grim -g "$area" "$file"
      kdeconnect-cli --device "$device" --share "$file"
      notify-send -a capture -i smartphone "Sent to the phone" "$(basename "$file")"
    '';
  };

  # the menu tree: key (a noctalia chord), label, glyph, then a command or
  # more items
  run = key: label: glyph: cmd: {
    inherit
      key
      label
      glyph
      cmd
      ;
  };
  bind =
    key: combo: label: glyph:
    run key label glyph (bindCmd combo);
  menu = key: label: glyph: items: {
    inherit
      key
      label
      glyph
      items
      ;
  };
  panel = id: "${msg} panel-toggle ${id}";
  tab = name: "${msg} panel-open control-center ${name}";
  find = prefix: "${msg} panel-open launcher '/${prefix} '";

  root = {
    label = "Leader";
    items = [
      (run "space" "Search everything" "search" "${msg} panel-open launcher")
      (bind "t" "SUPER,t" "Terminal (drop-down)" "terminal")
      (bind "e" "SUPER,e" "Notes (Emacs, drop-down)" "notes")
      (bind "j" "SUPER,Tab" "Jump to a window (by letter)" "arrow-right")
      (run "o" "Overview of the windows" "layout-grid" "${mmsg} dispatch toggleoverview")
      (bind "u" "SUPER,u" "The window asking for attention" "bell-ringing")
      (bind "v" "SUPER,v" "Clipboard history" "clipboard")
      (run "r" "Run a command" "terminal-2" (find "run"))
      (run "f" "Find a file" "file-search" (find "f"))
      (run "b" "Bluetooth devices" "bluetooth" (find "bt"))
      (bind "slash" "SUPER,slash" "Every shortcut" "keyboard")
      (menu "a" "Apps" "apps" [
        (bind "t" "SUPER,Return" "Terminal (with tmux)" "terminal")
        (run "w" "Web browser (the default)" "world"
          "uwsm app -- \"$(${pkgs.xdg-utils}/bin/xdg-settings get default-web-browser)\""
        )
        (bind "l" "SUPER+SHIFT,b" "LibreWolf" "brand-firefox")
        (bind "f" "SUPER+ALT,n" "Files (Nautilus)" "folder")
        (bind "y" "SUPER,y" "Files in the terminal (yazi)" "folder")
        (run "e" "Emacs" "edit" "emacsclient -cn")
        (bind "c" "SUPER,c" "Capture a task, note or link (org)" "checkbox")
        (bind "a" "SUPER,p" "Every app" "apps")
      ])
      (menu "w" "Windows" "app-window" [
        (bind "j" "SUPER,Tab" "Jump to a window (by letter)" "arrow-right")
        (run "o" "Overview (all tags)" "layout-grid" "${mmsg} dispatch toggleoverview")
        (run "t" "Overview (this tag)" "layout-grid" "${mmsg} dispatch toggleoverview,1")
        (run "s" "Search the windows" "search" (find "win"))
        (bind "f" "SUPER,f" "Fullscreen" "maximize")
        (run "l" "Float / tile" "picture-in-picture" "${mmsg} dispatch togglefloating")
        (run "g" "On every tag (sticky)" "pin" "${mmsg} dispatch toggle_global")
        (bind "m" "SUPER,minus" "Minimize" "minus")
        (bind "r" "SUPER+SHIFT,minus" "Bring back a minimized one" "arrow-back-up")
        (bind "a" "SUPER+SHIFT,a" "Tag to the other monitor" "device-desktop")
        (bind "z" "SUPER,s" "Special (scratch) tag" "layers-subtract")
        (bind "q" "SUPER+SHIFT,q" "Close" "x")
      ])
      (menu "s" "System" "settings" [
        (bind "l" "SUPER+SHIFT,r" "Lock the screen" "lock")
        (bind "u" "SUPER+SHIFT,u" "Update the system (rebuild)" "package")
        (run "d" "Dotnix doctor (system health)" "activity" (panel "dotnix/command:health"))
        (run "p" "Flake updates" "refresh" (panel "dotnix/updates:panel"))
        (run "w" "Wi-Fi" "wifi" (tab "network"))
        (run "b" "Bluetooth" "bluetooth" (tab "bluetooth"))
        (run "a" "Audio" "volume" (tab "audio"))
        (run "v" "VPN" "shield" (panel "dotnix/vpn:panel"))
        (run "c" "Caffeine (stay awake)" "coffee" "${msg} caffeine-toggle")
        (run "t" "Themes" "palette" (panel "dotnix/theme:picker"))
        (run "f" "Fonts and icons" "typography" (panel "dotnix/theme:fonts"))
        (run "x" "Session (log out, reboot, power off)" "power" (panel "session"))
      ])
      (menu "n" "Notifications" "bell" [
        (bind "n" "SUPER,n" "Dismiss the ones on screen" "bell-x")
        (run "h" "History" "history" (tab "notifications"))
        (run "o" "Open the latest" "external-link" "${msg} notification-invoke-latest")
        (bind "d" "SUPER+CTRL,n" "Do not disturb" "bell-off")
      ])
      (menu "c" "Capture" "camera" [
        (bind "c" "NONE,Print" "Area to the clipboard" "crop")
        (bind "e" "SUPER,Print" "Area to annotate (satty)" "pencil")
        (bind "t" "SUPER+SHIFT,y" "Copy the text in an area (OCR)" "text-recognition")
        (run "q" "Read a QR code" "qrcode" "capture-qr")
        (run "p" "Send an area to the phone" "device-mobile" "capture-phone")
        (bind "k" "SUPER+SHIFT,p" "Pick a color" "color-picker")
      ])
      (menu "m" "Media" "music" [
        (run "space" "Play / pause" "player-play" "playerctl play-pause")
        (run "n" "Next" "player-skip-forward" "playerctl next")
        (run "p" "Previous" "player-skip-back" "playerctl previous")
        (bind "m" "SUPER+SHIFT,m" "Mute the output" "volume-off")
        (bind "i" "NONE,XF86AudioMicMute" "Mute the microphone" "microphone-off")
      ])
    ];
  };

  # every chord the panel listens to: the keys of every level, and Backspace
  chords =
    let
      keysOf = items: lib.concatMap (i: [ i.key ] ++ lib.optionals (i ? items) (keysOf i.items)) items;
    in
    lib.unique (keysOf root.items ++ [ "backspace" ]);

  # /do: the same actions, findable by name (also in the plain search), each
  # with its keys on the leader
  actions =
    let
      name =
        key:
        {
          space = "Space";
          slash = "/";
        }
        .${key} or (lib.toUpper key);
      flat =
        group: keys: items:
        lib.concatMap (
          i:
          if i ? items then
            flat i.label (keys ++ [ (name i.key) ]) i.items
          else
            lib.optional (i.key != "space") {
              inherit (i) glyph cmd;
              title = i.label;
              subtitle = lib.concatStringsSep " " (
                lib.optional (group != null) "${group} ·" ++ [ "Super+D" ] ++ keys ++ [ (name i.key) ]
              );
            }
        ) items;
    in
    flat null [ ] root.items;

  json = name: value: (pkgs.formats.json { }).generate name value;
in
{
  options.dotnix.desktop.command.enable = lib.mkEnableOption ''
    the leader menu (Super+D), the launcher's /do, /bt, /f and /run, and the
    capture extras (QR code, to the phone); every existing bind stays
  '';

  config = lib.mkIf cfg.enable {
    home.packages = [
      captureQr
      capturePhone
      pkgs.playerctl
    ];

    dotnix.desktop.noctalia.plugins.command = {
      src = ./plugin;
      manifest = {
        name = "Command";
        icon = "command";
        # height = "content" (42)
        plugin_api = 42;
        description = "The leader menu and the launcher's /do, /bt, /f and /run.";
        panel = [
          {
            id = "health";
            entry = "health.luau";
            width = 450;
            height = 660;
            placement = "attached";
            position = "auto";
          }
          {
            id = "leader";
            entry = "leader.luau";
            width = 640;
            height = "content";
            max_height = 720;
            # from the bar, like the control center
            placement = "attached";
            position = "auto";
            keyboard_focus = "exclusive";
            capture_keys = chords;
          }
        ];
        launcher_provider = [
          {
            id = "do";
            entry = "actions.luau";
            prefix = "do";
            glyph = "bolt";
            include_in_global_search = true;
          }
          {
            id = "bt";
            entry = "bluetooth.luau";
            prefix = "bt";
            glyph = "bluetooth";
          }
          {
            id = "f";
            entry = "files.luau";
            prefix = "f";
            glyph = "file-search";
            debounce_ms = 150;
          }
          {
            id = "run";
            entry = "run.luau";
            prefix = "run";
            glyph = "terminal-2";
          }
        ];
      };
      files = {
        "leader.json" = json "leader.json" root;
        "actions.json" = json "actions.json" actions;
        "tools.json" = json "tools.json" {
          bluetoothctl = "${pkgs.bluez}/bin/bluetoothctl";
          fd = lib.getExe pkgs.fd;
          home = config.home.homeDirectory;
          # its own app id: floating, not sent to the terminals' tag (mango)
          terminal = [
            "foot"
            "--app-id=run-command"
          ];
        };
      };
    };
  };
}
