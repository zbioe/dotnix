{
  config,
  lib,
  pkgs,
  dotlib,
  unstable,
  ...
}:
let
  cfg = config.dotnix.desktop;
  sessions = {
    mango = "mango-uwsm";
    gnome = "gnome";
  };
  inherit (lib) mkIf mkOption types;
in
{
  imports = [
    ./mango.nix
    ./sddm.nix
    ./gdm.nix
    ./gnome.nix
    ./gnome-themes.nix
    ./fonts.nix
    ./browsers
    ./boot-screens.nix
    ./activity.nix
    ./rebuild.nix
  ];

  options.dotnix.desktop = {
    enable = lib.mkEnableOption "the graphical desktop";
    mango.enable = dotlib.mkItem cfg "the mango session";
    default = dotlib.mkMain [
      "mango"
      "gnome"
    ] "session logged into";
    greeter = mkOption {
      type = types.nullOr (
        types.enum [
          "sddm"
          "gdm"
        ]
      );
      default = null;
    };
    autoLogin = lib.mkEnableOption "logging into the default session without the greeter";
    inputMethod = mkOption {
      type = types.nullOr (types.enum [ "fcitx5" ]);
      default = null;
    };
    passwordlessLoginKeyring = lib.mkEnableOption "an unencrypted login keyring on first use";
    secrets = mkOption {
      type = types.nullOr (types.enum [ "gnome-keyring" ]);
      default = null;
      description = "Who answers the Secret Service (browsers, noctalia's calendar, backups).";
    };
  };

  config = mkIf cfg.enable {
    assertions = [ (dotlib.assertMain "dotnix.desktop" cfg) ];

    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";
      GDK_BACKEND = "wayland";
      # Emacs xwidgets fight the GPU's hardware acceleration without these
      WEBKIT_DISABLE_DMABUF_RENDERER = "1";
      WEBKIT_DISABLE_COMPOSITING_MODE = "1";
    };

    i18n.inputMethod = mkIf (cfg.inputMethod == "fcitx5") {
      enable = true;
      type = "fcitx5";
      fcitx5.waylandFrontend = true;
      fcitx5.addons = [ pkgs.fcitx5-gtk ];
    };

    services.gnome.gnome-keyring.enable = cfg.secrets == "gnome-keyring";
    # GDM would set it as every account's session each time it starts (its
    # set-session), over the GNOME the other accounts get: there it is the
    # main account's own, in its AccountsService file below
    services.displayManager.defaultSession = mkIf (
      cfg.default != null && cfg.greeter != "gdm"
    ) sessions.${cfg.default};
    systemd.tmpfiles.rules = mkIf (cfg.greeter == "gdm") (
      [
        "d /var/lib/AccountsService 0775 root root -"
        "d /var/lib/AccountsService/users 0700 root root -"
      ]
      # (/ goes back to empty at boot: written again each time)
      ++
        lib.optional (cfg.default != null)
          "f /var/lib/AccountsService/users/${config.dotnix.core.user.name} 0600 root root - [User]\\nSession=${sessions.${cfg.default}}\\n"
    );
    services.displayManager.autoLogin = mkIf cfg.autoLogin {
      enable = true;
      user = config.dotnix.core.user.name;
    };

    xdg.portal = {
      enable = true;
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
      config.common.default = [ "gtk" ];
    };
    # GTK settings backend (`theme` writes the color scheme there)
    programs.dconf.enable = true;
    # Qt apps through qt5ct/qt6ct, whose palette and fonts `theme` writes
    qt = {
      enable = true;
      platformTheme = "qt5ct";
    };
    # GTK4 reloads its gtk.css when it changes, so libadwaita apps follow `theme`
    # live; swapped into the closure without rebuilding the apps
    system.replaceDependencies.replacements =
      import ../../overlays/gtk4-live.nix [
        pkgs.gtk4
        unstable.gtk4
      ]
      # its keyrings without a password broke on secrets holding a newline
      # (Proton VPN's); swapped in too: as an overlay it rebuilt gnome-shell
      ++ lib.optional (cfg.secrets == "gnome-keyring") {
        oldDependency = pkgs.gnome-keyring;
        newDependency = pkgs.gnome-keyring.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            ../../overlays/patches/gnome-keyring-textual-secret-escape.patch
          ];
        });
      };

    # location from nearby Wi-Fi, for noctalia's weather and sunrise/sunset
    services.geoclue2 = {
      enable = true;
      appConfig.geoclue-where-am-i = {
        isAllowed = true;
        isSystem = false;
      };
    };

    services.udev.packages = [ pkgs.gnome-settings-daemon ];
    services.gvfs.enable = true;
    services.udisks2.enable = true;
    services.tumbler.enable = true;
  };
}
