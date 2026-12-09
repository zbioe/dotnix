# nt: installed by dotnix-install on 2026-12-08
{
  lib,
  pkgs,
  unstable,
  ...
}:
{
  imports = [
    ../common.nix
    ./hardware-configuration.nix
    ./hardware.nix
  ];

  networking.hostName = "nt";

  # 6.18 LTS: NVIDIA's open module for it is on cache.nixos.org (zen's isn't),
  # and the live ISO ran all of this laptop's hardware on it
  dotnix.core.boot.kernel = lib.mkForce pkgs.linuxPackages_6_18;
  # Intel's thermal control (the laptop's DPTF, INT3400)
  services.thermald.enable = true;

  dotnix = {
    core.user.passwordFile = "/persist/secrets/zbioe.passwd";
    # Amanda's account (`mkpasswd | sudo tee /persist/secrets/amanda.passwd`
    # once), in GNOME laid out like Zorin OS, with its browser as it comes
    # (no Dark Reader, no theme bridge), as on te
    core.user.others.amanda = {
      description = "Amanda";
      passwordFile = "/persist/secrets/amanda.passwd";
      packages = [ unstable.brave ];
    };
    desktop.gnome = {
      enable = true;
      windowsLike = [ "amanda" ];
    };

    # its home, the first time (then `nh home switch`)
    core.homeActivation.enable = true;
    hardware = {
      # ABNT2 keyboard; her caps lock is a caps lock
      keyboard = {
        layout = "br";
        model = "abnt2";
        kanata.offFor = [ "amanda" ];
      };
      # RTX 4050 beside the Intel GPU, which drives the panel: on only when a
      # program asks for it (nvidia-offload); the HDMI port is wired to it
      graphics.nvidia = {
        enable = true;
        open = true;
        prime = {
          mode = "offload";
          intelBusId = "PCI:0:2:0";
          nvidiaBusId = "PCI:1:0:0";
        };
      };
      laptop.acerHealthMode.enable = true;
    };
    # Microsoft Intune: the Company Portal, enrolled with the work account
    services.intune.enable = true;
    storage = {
      disk = {
        enable = true;
        device = "/dev/nvme0n1";
        swapSize = "24G";
      };
      impermanence.enable = true;
      # a key on the stick (`sudo dotnix-key create /dev/sdX` once); without
      # it, the passphrase
      usbKey = {
        enable = true;
        timeout = 5;
      };
      snapshots.enable = true;
      # Proton Drive: `backup setup` once
      backup = {
        enable = true;
        cacheDir = "/var/lib/nodatacow/backup";
      };
    };
  };

  # the release it was installed with; do not change
  system.stateVersion = "26.05";
}
