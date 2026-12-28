{
  config,
  lib,
  pkgs,
  unstable,
  dotlib,
  ...
}:
let
  cfg = config.dotnix.services.containers;
  daemon = {
    # `-p 3000:3000` binds to localhost unless an address is given: docker's
    # own iptables rules bypass the firewall, so 0.0.0.0 meant the whole LAN
    ip = "127.0.0.1";
    dns = [
      "1.1.1.1"
      "8.8.8.8"
    ];
    # the build cache grew to 54 GB on its own
    builder.gc = {
      enabled = true;
      defaultReservedSpace = "10GB";
      defaultMaxUsedSpace = "20GB";
    };
  };
in
{
  options.dotnix.services.containers = {
    enable = lib.mkEnableOption "containers";
    docker = {
      enable = dotlib.mkItem cfg "Docker";
      rootless = lib.mkEnableOption "Docker as your user (images in ~/.local/share/docker)";
    };
    podman.enable = dotlib.mkItem cfg "Podman (rootless by design; distrobox's engine)";
    distrobox.enable = dotlib.mkItem cfg "Distrobox";
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.docker.enable && !cfg.docker.rootless) {
      virtualisation.docker = {
        enable = true;
        package = unstable.docker;
        daemon.settings = daemon // {
          storage-driver = "btrfs";
        };
      };
      fileSystems."/var/lib/docker" = {
        device = "/var/lib/nodatacow/docker";
        fsType = "none";
        options = [ "bind" ];
      };
      users.users.${config.dotnix.core.user.name}.extraGroups = [ "docker" ];
    })
    # the docker group is root in all but name; rootless runs the daemon as you
    (lib.mkIf (cfg.docker.enable && cfg.docker.rootless) {
      virtualisation.docker.rootless = {
        enable = true;
        package = unstable.docker;
        setSocketVariable = true;
        daemon.settings = daemon;
      };
      # (not the login screen's user, nor other accounts; over its "!root")
      systemd.user.services.docker.unitConfig.ConditionUser = lib.mkForce config.dotnix.core.user.name;
    })
    (lib.mkIf cfg.podman.enable {
      virtualisation.podman.enable = true;
    })
    (lib.mkIf cfg.distrobox.enable {
      environment.systemPackages = [ pkgs.distrobox ];
      # rootless docker can't remount what distrobox needs; podman can
      environment.etc."distrobox/distrobox.conf".text = lib.mkIf cfg.podman.enable ''
        container_manager="podman"
      '';
    })
  ];
}
