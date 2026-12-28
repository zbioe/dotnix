# The shared dotnix desktop; hosts/<host> only adds its hardware
{ config, pkgs, ... }:
{
  environment.systemPackages = [ (pkgs.callPackage ../pkgs/dotnix { }) ];
  environment.etc."dotnix-health.json".text = builtins.toJSON {
    backup =
      if config.dotnix.storage.backup.enable then config.dotnix.storage.backup.cacheDir else null;
    bluetooth = config.dotnix.hardware.bluetooth.enable;
    secureBoot = config.dotnix.core.boot.secureBoot.enable;
    installTest = config.dotnix.services.installTest.enable;
  };

  dotnix = {
    core = {
      boot = {
        enable = true;
        kernel = pkgs.linuxPackages_zen;
      };
      compat.enable = true;
      updates.enable = true;
      # the login password, searx's key and the Wi-Fi networks: secrets/common.yaml
      secrets.enable = true;
      # privsec.dev's Desktop Linux Hardening, what fits a desktop
      hardening = {
        kernel.enable = true;
        sysctl.enable = true;
        coreDumps.block = true;
      };
      time.nts.enable = true;
    };

    hardware = {
      graphics.enable = true;
      audio = {
        enable = true;
        server = "pipewire";
      };
      bluetooth = {
        enable = true;
        powerOnBoot = true;
      };
      keyboard = {
        enable = true;
        kanata = {
          internal.enable = true;
          external.enable = true;
        };
      };
      ddc.enable = true;
      webcam.enable = true;
      firmware.enable = true;
    };

    network = {
      ssh.enable = true;
      wifi.enable = true;
      dnssec.enable = true;
      privacy = {
        macAddress.enable = true;
        hideHostname.enable = true;
      };
      vpn = {
        proton.enable = true;
        warp.enable = true;
        killswitch.enable = true;
      };
    };

    desktop = {
      enable = true;
      mango.enable = true;
      default = "mango";
      greeter = "gdm";
      inputMethod = "fcitx5";
      secrets = "gnome-keyring";
      fonts.enable = true;
      bootScreens.enable = true;
      browsers = {
        librewolf.enable = true;
        chromium.enable = true;
        brave.enable = true;
        default = "chromium";
        protonPass.enable = true;
      };
      # what the time goes to, local only (home/desktop/activity)
      activity.enable = true;
      # System Update: built as you, switched after the shell's polkit dialog
      rebuild.enable = true;
    };

    # SMART and a monthly scrub, on the Activity dashboard
    storage.health.enable = true;
    # Albion's client (7.5G), downloaded again by its launcher; Proton
    # Bridge's copy of the mail, which is on Proton's servers; and what was
    # downloaded (ISOs, ROMs), which can be fetched again
    storage.backup.exclude = [
      ".var/app/com.albiononline.AlbionOnline/.albiononline"
      ".local/share/protonmail"
      "Downloads"
      "android"
      # containers and VM disks: local only, rebuilt or pulled again
      ".local/share/docker"
      ".local/share/containers"
      "**/*.qcow2"
    ];
    # rewritten all day: under hourly snapshots each rewrite kept its old
    # blocks (2026-12: VM disks and Docker filled the disk, some 200 GB held)
    storage.snapshots.exclude = [
      { path = ".local/share/docker"; }
      { path = ".local/share/containers"; }
    ];

    services = {
      containers = {
        # the system's images and volumes stay in /var/lib/nodatacow/docker
        # until moved: rootless = false brings them back for that
        docker = {
          enable = true;
          rootless = true;
        };
        podman.enable = true;
        distrobox.enable = true;
      };
      vms = {
        libvirt.enable = true;
        waydroid.enable = true;
      };
      ai = {
        ollama.enable = true;
        openWebui.enable = true;
      };
      mail.protonBridge.enable = true;
      flatpak = {
        enable = true;
        restrict.enable = true;
        allow."com.albiononline.AlbionOnline" = ''
          [Context]
          sockets=x11;pulseaudio;
          shared=network;ipc;
          devices=dri;shm;
        '';
      };
      searx.enable = true;
      kdeconnect.enable = true;
      localsend.enable = true;
    };

    packages = {
      base.enable = true;
      desktop.enable = true;
      nix.enable = true;
      dev.enable = true;
      cloud.enable = true;
      ai.enable = true;
      security.enable = true;
      pentest.enable = true;
      media.enable = true;
      office.enable = true;
      chat.enable = true;
      games = {
        enable = true;
        chess.enable = true;
      };
      phone.enable = true;
    };
  };
}
