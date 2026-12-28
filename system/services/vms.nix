{
  config,
  lib,
  pkgs,
  unstable,
  dotlib,
  ...
}:
let
  cfg = config.dotnix.services.vms;
in
{
  options.dotnix.services.vms = {
    enable = lib.mkEnableOption "virtual machines";
    libvirt.enable = dotlib.mkItem cfg "libvirt (virt-manager)";
    waydroid.enable = dotlib.mkItem cfg "Waydroid (Android)";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.libvirt.enable {
      virtualisation.libvirtd = {
        enable = true;
        qemu.swtpm.enable = true;
      };
      # the Cloud Hypervisor driver: unused here (QEMU's is another daemon),
      # and it brings a package with an open advisory (GHSA-v7p5-939x-236r)
      systemd.services.virtchd.enable = false;
      # its stop messages would land over the shutdown splash
      systemd.services.libvirt-guests.serviceConfig.StandardOutput = "journal";
      virtualisation.spiceUSBRedirection.enable = true;
      environment.persistence = lib.mkIf config.dotnix.storage.impermanence.enable {
        # the VMs' disks, saved RAM and dumps: big, outside snapshots and backup
        "/var/lib/nodatacow".directories = [
          "/var/lib/libvirt"
          "/var/lib/libvirt/qemu/save"
          "/var/lib/libvirt/qemu/ram"
          "/var/lib/libvirt/qemu/dump"
        ];
        # what defines them (XML, UEFI variables, snapshots) and their
        # secrets: small, in the backup
        "/persist".directories = [
          "/var/lib/libvirt/qemu"
          {
            directory = "/var/lib/libvirt/secrets";
            mode = "0700";
          }
        ];
      };
      programs.virt-manager.enable = true;
      users.users.${config.dotnix.core.user.name}.extraGroups = [
        "libvirtd"
        "kvm"
      ];
      environment.systemPackages = with unstable; [
        swtpm # TPM emulator for Windows guests
        spice # remote display protocol
        spice-gtk # spice client widgets
        spice-protocol # spice headers
        virtio-win # Windows guest drivers
        win-spice # Windows guest tools
      ];
    })
    (lib.mkIf cfg.waydroid.enable {
      # Bytecode in the store changes the hash when an offline install copies it.
      systemd.services.waydroid-container.environment.PYTHONDONTWRITEBYTECODE = "1";
      virtualisation.waydroid = {
        enable = true;
        package = pkgs.waydroid-nftables;
      };
      fileSystems."/var/lib/waydroid" = {
        device = "/var/lib/nodatacow/waydroid";
        fsType = "none";
        options = [ "bind" ];
      };
      environment.systemPackages = with pkgs; [
        waydroid-helper # waydroid settings GUI
        mtkclient # MediaTek flash and repair tool
      ];
      networking.firewall.trustedInterfaces = [ "waydroid0" ];
      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = 1;
        "net.ipv4.conf.all.forwarding" = 1;
      };
    })
  ];
}
