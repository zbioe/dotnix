{
  config,
  lib,
  pkgs,
  unstable,
  dotlib,
  ...
}:
let
  cfg = config.dotnix.packages.desktop;
  # nixpkgs wraps anydesk with `--prefix GDK_BACKEND : x11`, which turns our
  # session's `GDK_BACKEND=wayland` into `x11:wayland` (invalid for GTK, which
  # expects commas) and breaks startup; also expose libpipewire-0.3.so.0.
  anydeskWrapped = pkgs.symlinkJoin {
    name = "anydesk-${pkgs.anydesk.version}";
    paths = [ pkgs.anydesk ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/anydesk \
        --set GDK_BACKEND x11 \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ pkgs.pipewire ]}
    '';
    inherit (pkgs.anydesk) meta;
  };
in
{
  options.dotnix.packages.desktop = dotlib.mkPackages "desktop utilities";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = dotlib.packagesOf cfg (
      with pkgs;
      [
        libnotify # notify-send
        playerctl # media player control
        brightnessctl # screen brightness
        wl-clipboard # clipboard from the terminal
        wtype # types text from scripts
        slurp # select a screen region
        grim # screenshots
        tesseract # text from images
        imagemagick # image editing from the terminal
        wdisplays # monitor layout
        wlr-randr # monitor settings from the terminal
        hyprpicker # color picker
        nautilus # file manager
        geeqie # image viewer
        pavucontrol # sound control
        alacritty # terminal
        adwaita-icon-theme # fallback icons
        anydeskWrapped # remote desktop
        rustdesk-flutter # remote desktop
        unstable.tor-browser # browser over tor
      ]
    );
  };
}
