{
  config,
  lib,
  pkgs,
  unstable,
  dotlib,
  ...
}:
let
  cfg = config.dotnix.core.boot;
  # (enrolls on firmware that leaves its empty keys in place)
  sbctl = pkgs.callPackage ../../pkgs/sbctl { };
  # (cards as udev finishes with them, watched before looking at those there)
  waitForGpu = pkgs.writeShellScript "wait-for-gpu" ''
    exec {events}< <(exec ${config.boot.initrd.systemd.package}/bin/udevadm monitor --udev --subsystem-match=drm --property)
    # gone with this script, and waited for: a monitor still in
    # plymouth-start's cgroup when this ends (even one dying) makes systemd
    # refuse to start plymouthd ("left-over process"), and the password is
    # asked as text
    monitor=$!
    trap 'kill "$monitor" 2>/dev/null; wait "$monitor" 2>/dev/null' EXIT
    line=x
    until [ "$line" = "" ]; do read -r line <&"$events" || exit 0; done
    gpu() { [ -e "$1/device/vendor" ]; }
    for card in /sys/class/drm/card[0-9]*; do gpu "$card" && exit 0; done
    deadline=$((SECONDS + 8))
    while [ "$SECONDS" -lt "$deadline" ] && read -r -t $((deadline - SECONDS)) line <&"$events"; do
      case $line in
      DEVNAME=/dev/dri/card*) gpu "/sys/class/drm/''${line##*/}" && exit 0 ;;
      esac
    done
    exit 0
  '';
  inherit (lib) types mkOption mkIf;
  # DRM drivers that bring up a real card in the initrd
  gpuDrivers = [
    "amdgpu"
    "radeon"
    "i915"
    "xe"
    "nouveau"
    "nvidia"
    "nvidia_drm"
    "virtio_gpu"
    "bochs"
    "qxl"
    "vmwgfx"
  ];
  gpuInInitrd = lib.any (m: lib.elem m gpuDrivers) (
    config.boot.initrd.kernelModules ++ config.boot.initrd.availableKernelModules
  );
  luks = config.boot.initrd.luks.devices.enc;

  # the disk opens with the TPM and a PIN while the boot chain is the signed
  # one (PCR 7: Secure Boot's state and keys); the passphrase still works.
  # --offer (dotnix-firstboot): asks first, and only when not enrolled yet
  tpm2Enroll = pkgs.writeShellApplication {
    name = "dotnix-tpm2-enroll";
    runtimeInputs = [
      config.systemd.package
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      [ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
      if [ "''${1:-}" = --offer ]; then
        systemd-cryptenroll ${luks.device} | grep -qw tpm2 && exit 0
      fi
      sb=$(od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null || true)
      if [ "''${sb##* }" != 1 ]; then
        echo "Secure Boot is off: turn it on in the firmware setup, then dotnix-tpm2-enroll" >&2
        [ "''${1:-}" = --offer ] && exit 0
        exit 1
      fi
      if [ "''${1:-}" = --offer ]; then
        read -rp "Open the disk with the TPM and a PIN from now on (the passphrase keeps working)? [Y/n] " a
        [[ $a != [nN]* ]] || exit 0
      fi
      systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-with-pin=yes \
        --tpm2-pcrs=7 ${luks.device}
    '';
  };

  # this host's Secure Boot keys to a machine being installed (dotnix-install
  # waits for them in its live system): one set of keys for every host, so a
  # stick signed on one boots on all of them
  sbctlDir = if config.dotnix.storage.impermanence.enable then "/persist/var/lib" else "/var/lib";
  sbctlSend = pkgs.writeShellApplication {
    name = "dotnix-sbctl-send";
    runtimeInputs = with pkgs; [
      gnutar
      openssh
    ];
    text = ''
      [ $# -ge 1 ] || { echo "usage: dotnix-sbctl-send [SSH OPTION...] ADDRESS (of the live system installing)" >&2; exit 2; }
      sudo test -f ${sbctlDir}/sbctl/keys/db/db.key || { echo "no Secure Boot keys here yet" >&2; exit 1; }
      sudo tar -C ${sbctlDir} -cf - sbctl |
        ssh "''${@:1:$#-1}" "${config.dotnix.core.user.name}@''${!#}" 'umask 077; cat > /tmp/dotnix-sbctl.tar.part && mv /tmp/dotnix-sbctl.tar.part /tmp/dotnix-sbctl.tar'
      echo "sent: dotnix-install goes on"
    '';
  };
in
{
  options.dotnix.core.boot = {
    enable = lib.mkEnableOption "booting an encrypted btrfs disk";
    loader = mkOption {
      type = types.enum [
        "grub"
        "limine"
      ];
      default = "grub";
      description = "limine for Secure Boot; grub picks the boot theme at boot time (desktop.bootScreens).";
    };
    # Limine signed with this host's own keys (sbctl, in /var/lib/sbctl), and
    # the hashes of kernels and initrds in its signed config: what boots
    # can't be swapped on the unencrypted /boot
    secureBoot.enable = lib.mkEnableOption "Secure Boot (Limine and sbctl; see the README first)";
    tpm2.enable = lib.mkEnableOption "unlocking the disk with the TPM and a PIN (`dotnix-tpm2-enroll` once)";
    windows = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "12345678-1234-1234-1234-123456789abc";
      description = "PARTUUID of a Windows EFI System Partition to chainload from Limine.";
    };
    kernel = mkOption {
      type = types.raw;
      default = pkgs.linuxPackages;
      example = lib.literalExpression "pkgs.linuxPackages_zen";
    };
    # the kernel built here instead of cache.nixos.org's: the GitHub workflow
    # (.github/workflows/kernel.yml) builds it into zbioe.cachix.org
    fastKernel.enable = lib.mkEnableOption ''
      the kernel's two slow boot steps made faster, without dropping any
      protection: the RAM zeroed by init_on_free on all cores
      (DEFERRED_STRUCT_PAGE_INIT, -1.7 s on te's 64 GB) and loading big
      modules like amdgpu without ftrace's per-function symbol scan (Lawrence
      Lin's fix, queued upstream; -2.5 s on te)'';
    plymouth.enable = dotlib.mkItem cfg "the boot splash";
  };

  config = mkIf cfg.enable {
    # systemd starts no mount while its watch on the mount table is over 5
    # changes a second, until the second is up; the root's and the persisted
    # paths' mounts go over it at every boot, holding the next mounts (and
    # binfmt, behind its automount) a second in the initrd and after
    systemd.managerEnvironment.SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST = "50";

    boot = {
      kernelPackages = cfg.kernel;
      kernelPatches = lib.optionals cfg.fastKernel.enable [
        {
          name = "deferred-struct-page-init";
          patch = null;
          structuredExtraConfig.DEFERRED_STRUCT_PAGE_INIT = lib.kernel.yes;
        }
        {
          # v2 of "ftrace: Drop weak function locations of modules when
          # loading them" (linux-trace-kernel, 2026-10-04); drop once merged
          name = "ftrace-module-weak-locs";
          patch = ./patches/ftrace-module-weak-locs.patch;
        }
      ];
      consoleLogLevel = 0;
      initrd = {
        systemd.enable = true;
        # see systemd.managerEnvironment below
        systemd.managerEnvironment.SYSTEMD_DEFAULT_MOUNT_RATE_LIMIT_BURST = "50";
        verbose = false;
        availableKernelModules = [
          "nvme"
          "xhci_pci"
          "usb_storage"
          "sd_mod"
        ];
        kernelModules = [
          "xhci_pci"
          "usb_storage"
          "uas"
          "usbcore"
        ];
      };
      binfmt.emulatedSystems = [ "aarch64-linux" ];
      kernelModules = [
        "vfat"
        "uas"
        "usb_storage"
        "usbcore"
        "xhci_pci"
        "cryptd"
        "nls_cp437"
        "nls_iso8859_1"
      ];
      # silent boot
      kernelParams = [
        "quiet"
        "splash"
        "boot.shell_on_fail"
        "rd.systemd.show_status=false"
        "systemd.show_status=false"
        # no blinking cursor between splash, display manager and shutdown
        "vt.global_cursor_default=0"
        "rd.udev.log_level=3"
        "udev.log_priority=3"
      ];
      plymouth = {
        inherit (cfg.plymouth) enable;
        font = "${pkgs.hack-font}/share/fonts/truetype/Hack-Regular.ttf";
        logo = "${pkgs.nixos-icons}/share/icons/hicolor/128x128/apps/nix-snowflake.png";
      };
      # plymouth picks its splash as soon as it starts: before the GPU driver
      # is up it only has the text console, falls back to the text splash and
      # keeps it (boot messages on screen to the end). So it starts once a
      # real GPU (a DRM card on PCI, not the firmware's simpledrm) is there,
      # waiting at most 8s.
      # With no GPU driver in the initrd (a new install's first boot, before
      # its hardware.nix) no card comes: no waiting then
      initrd.systemd.storePaths = mkIf gpuInInitrd [ waitForGpu ];
      initrd.systemd.services.plymouth-start.serviceConfig.ExecStartPre = mkIf gpuInInitrd [
        "${waitForGpu}"
      ];
      supportedFilesystems = {
        btrfs = true;
      };
      loader = {
        efi.canTouchEfiVariables = false;
        systemd-boot.enable = false;
        # Limine has no key to show a menu at 0: a blank second, any key shows it
        timeout = if cfg.loader == "limine" then 1 else 0;
        limine = mkIf (cfg.loader == "limine") {
          enable = true;
          # 12.9.1+: a key during the quiet second no longer leaves the menu blank
          package = unstable.limine;
          extraConfig = "quiet: yes";
          extraEntries = lib.optionalString (cfg.windows != null) ''
            /Windows
                protocol: efi
                path: guid(${cfg.windows}):/EFI/Microsoft/Boot/bootmgfw.efi
          '';
          efiInstallAsRemovable = true;
          maxGenerations = 5;
          secureBoot = mkIf cfg.secureBoot.enable {
            enable = true;
            inherit sbctl;
            # the first rebuild with it makes the keys and, in Setup Mode,
            # enrolls them next to Microsoft's (GPU firmware needs those)
            autoGenerateKeys = true;
            autoEnrollKeys = {
              enable = true;
              # not --firmware-builtin: without the firmware's dbDefault (not
              # every one has it) it fails the whole enrollment
              extraArgs = [ "--microsoft" ];
            };
          };
          panicOnChecksumMismatch = cfg.secureBoot.enable;
        };
        grub = mkIf (cfg.loader == "grub") {
          enable = true;
          device = "nodev";
          efiSupport = true;
          gfxmodeEfi = "1920x1200";
          efiInstallAsRemovable = true;
          # /boot is 1G and each initrd carries every plymouth theme (~75M)
          configurationLimit = 5;
        };
      };
    };

    assertions = [
      {
        assertion = cfg.secureBoot.enable -> cfg.loader == "limine";
        message = "dotnix.core.boot.secureBoot needs loader = \"limine\"";
      }
      {
        assertion = cfg.tpm2.enable -> cfg.secureBoot.enable;
        message = "dotnix.core.boot.tpm2 binds to Secure Boot (PCR 7): enable secureBoot first";
      }
      {
        assertion = cfg.windows != null -> cfg.loader == "limine";
        message = "dotnix.core.boot.windows needs loader = \"limine\"";
      }
    ];

    # sbctl's keys straight in /persist (so in the daily backup too,
    # system/storage/backup.nix), there before the rebuild that turns
    # secureBoot on creates them. /var/lib/sbctl, which Limine and fwupd read
    # as "keys made", is a link to them: broken until then, so that rebuild
    # makes and enrolls them, and the next ones only sign (a bind mount would
    # leave Limine unsigned)
    systemd.tmpfiles.rules = mkIf (cfg.secureBoot.enable && sbctlDir != "/var/lib") [
      "L /var/lib/sbctl - - - - ${sbctlDir}/sbctl"
    ];
    environment.etc."sbctl/sbctl.conf" =
      mkIf (cfg.loader == "limine" && config.dotnix.storage.impermanence.enable)
        {
          text =
            let
              dir = "/persist/var/lib/sbctl";
              key = name: {
                privkey = "${dir}/keys/${name}/${name}.key";
                pubkey = "${dir}/keys/${name}/${name}.pem";
                type = "file";
              };
            in
            builtins.toJSON {
              landlock = true;
              keydir = "${dir}/keys";
              guid = "${dir}/GUID";
              files_db = "${dir}/files.json";
              bundles_db = "${dir}/bundles.json";
              keys = {
                pk = key "PK";
                kek = key "KEK";
                db = key "db";
              };
            };
        };
    # Limine sits at the removable path (it boots wherever the firmware's
    # entries are lost), which the firmware lists as "UEFI OS": an entry
    # named NixOS for it, written once
    systemd.services.dotnix-boot-entry = mkIf (cfg.loader == "limine") {
      description = "A firmware boot entry named NixOS for Limine";
      wantedBy = [ "multi-user.target" ];
      unitConfig = {
        RequiresMountsFor = "/boot";
        ConditionPathExists = "/sys/firmware/efi/efivars";
      };
      serviceConfig.Type = "oneshot";
      path = with pkgs; [
        efibootmgr
        util-linux
        gnugrep
        coreutils
      ];
      script = ''
        efibootmgr | grep -q '^Boot[0-9A-F]\{4\}\*\? NixOS\b' && exit 0
        part=$(findmnt -no SOURCE /boot)
        n=$(cat "/sys/class/block/$(basename "$part")/partition")
        efibootmgr -q -c -d "/dev/$(lsblk -no PKNAME "$part")" -p "$n" -L NixOS -l '\EFI\BOOT\BOOTX64.EFI'
      '';
    };
    environment.systemPackages =
      lib.optionals cfg.secureBoot.enable [
        sbctl
        sbctlSend
      ]
      ++ lib.optional cfg.tpm2.enable tpm2Enroll;
    boot.initrd.luks.devices = mkIf cfg.tpm2.enable {
      enc.crypttabExtraOpts = [ "tpm2-device=auto" ];
    };

    # the splash stays on screen when plymouth quits, until the session draws
    # over it (no empty console in between)
    systemd.services.plymouth-quit.serviceConfig.ExecStart = [
      ""
      "-${config.boot.plymouth.package}/bin/plymouth quit --retain-splash"
    ];
  };
}
