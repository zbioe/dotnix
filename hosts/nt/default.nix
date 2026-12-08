# nt: installed by dotnix-install on 2026-12-08
{
  imports = [
    ../common.nix
    ./hardware-configuration.nix
    ./hardware.nix
  ];

  networking.hostName = "nt";

  dotnix = {
    core.user.passwordFile = "/persist/secrets/zbioe.passwd";

    # its home, the first time (then `nh home switch`)
    core.homeActivation.enable = true;
    hardware.keyboard.layout = "br";
    storage = {
      disk = {
        enable = true;
        device = "/dev/nvme0n1";
        swapSize = "24G";
      };
      impermanence.enable = true;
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
