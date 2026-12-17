# Shared laptops: a second account with GNOME and an unmodified Brave.
{ unstable, ... }:
{
  dotnix = {
    core.user.passwordFile = "/persist/secrets/zbioe.passwd";
    core.user.others.amanda = {
      description = "Amanda";
      passwordFile = "/persist/secrets/amanda.passwd";
      packages = [ unstable.brave ];
    };
    desktop.gnome = {
      enable = true;
      windowsLike = [ "amanda" ];
    };
    hardware.keyboard = {
      layout = "br";
      kanata.offFor = [ "amanda" ];
    };
    core.homeActivation.enable = true;
    storage = {
      disk.enable = true;
      impermanence.enable = true;
      usbKey = {
        enable = true;
        timeout = 5;
      };
      snapshots.enable = true;
      # Proton Drive: run `backup setup` once per machine.
      backup = {
        enable = true;
        cacheDir = "/var/lib/nodatacow/backup";
      };
    };
  };
}
