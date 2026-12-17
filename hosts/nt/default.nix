# nt: installed by dotnix-install on 2026-12-08
{
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../common.nix
    ../../profiles/family.nix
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
    hardware = {
      # ABNT2 keyboard; her caps lock is a caps lock
      keyboard = {
        model = "abnt2";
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
        device = "/dev/nvme0n1";
        swapSize = "24G";
      };
    };
  };

  # the release it was installed with; do not change
  system.stateVersion = "26.05";
}
