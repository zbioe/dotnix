# dotnix-install, dotnix-mount and dotnix-sbctl-keys: on the ISOs
# (iso/tools.nix, the flake from /etc/dotnix) and as `nix run .#install`
# (this flake, fetched), for a live system that predates them
{
  lib,
  pkgs,
  username,
  # the flake the machine is installed from
  src,
}:
let
  # (enrolls on firmware that leaves its empty keys in place)
  sbctl = pkgs.callPackage ../pkgs/sbctl { };
  mountAll = ''
    # subvolumes of system/storage/disk.nix on /mnt
    mount_all() {
      local o=compress=zstd,noatime
      mount -o subvol=root,$o /dev/mapper/enc /mnt
      mkdir -p /mnt/{home,nix,persist,var/log,var/lib/nodatacow,boot}
      mount -o subvol=home,$o /dev/mapper/enc /mnt/home
      mount -o subvol=nix,$o /dev/mapper/enc /mnt/nix
      mount -o subvol=persist,$o /dev/mapper/enc /mnt/persist
      mount -o subvol=log,$o /dev/mapper/enc /mnt/var/log
      mount -o subvol=nodatacow,noatime /dev/mapper/enc /mnt/var/lib/nodatacow
      mount -o umask=0077 /dev/disk/by-partlabel/dotnix-efi /mnt/boot
    }
  '';

  # Secure Boot keys for this machine, in /var/lib/sbctl: another machine's,
  # sent over SSH (dotnix-sbctl-send there) or from its backup, or new ones
  keys = pkgs.writeShellApplication {
    name = "dotnix-sbctl-keys";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      gnutar
      inotify-tools
      iproute2
      rclone
      restic
      sbctl
    ];
    text = ''
      [ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
      usage() { echo "usage: dotnix-sbctl-keys ssh | backup HOST | new" >&2; exit 2; }

      from_ssh() {
        # (sent already, before choosing, is fine too)
        echo "On the machine with the keys run: dotnix-adopt ADDRESS (or dotnix-sbctl-send), one of"
        ip -4 -o addr show scope global | awk '{ split($4, a, "/"); print "  " a[1] }'
        echo "Waiting for them (Enter: give up)..."
        # dotnix-sbctl-send moves it in whole; watched before looking, so it
        # can't land in between
        local fd watch giveup="" name=""
        exec {fd}< <(exec inotifywait -m -e moved_to --format %f /tmp 2>&1)
        watch=$!
        until [ "$name" = "Watches established." ]; do read -r name <&"$fd"; done
        if [ ! -s /tmp/dotnix-sbctl.tar ]; then
          if [ -t 0 ]; then
            # (<&0: not /dev/null, as for any other background job)
            { read -r; kill "$watch"; } <&0 &
            giveup=$!
          fi
          while read -r name <&"$fd"; do
            [ "$name" != dotnix-sbctl.tar ] || break
          done
          [ -z "$giveup" ] || kill "$giveup" 2>/dev/null || true
        fi
        kill "$watch" 2>/dev/null || true
        exec {fd}<&-
        [ -s /tmp/dotnix-sbctl.tar ] || return 1
        tar -C /var/lib -xf /tmp/dotnix-sbctl.tar
        shred -u /tmp/dotnix-sbctl.tar
      }

      # system/storage/backup.nix's repository of that host; RESTIC_REPOSITORY
      # (and RESTIC_PASSWORD) set beforehand pick another one
      from_backup() {
        local src=$1 u p code mp args
        if [ -z "''${RESTIC_REPOSITORY:-}" ]; then
          export RCLONE_CONFIG=/tmp/dotnix-rclone.conf
          # (the Proton login: gone however this ends)
          trap 'rm -f /tmp/dotnix-rclone.conf' EXIT
          echo "Proton Drive login"
          read -rp "Proton e-mail: " u
          read -rsp "Password: " p; echo
          read -rp "2FA code (empty if none): " code
          read -rsp "Mailbox password (empty unless two-password mode): " mp; echo
          args=(username "$u" password "$p")
          [ -z "$code" ] || args+=(2fa "$code")
          [ -z "$mp" ] || args+=(mailbox_password "$mp")
          rclone config create proton protondrive "''${args[@]}" >/dev/null || return 1
          unset p mp
          export RESTIC_REPOSITORY="rclone:proton:dotnix-backup/$src"
        fi
        if [ -z "''${RESTIC_PASSWORD:-}" ]; then
          read -rsp "Backup password of $src (\`backup password\` there, or Proton Pass): " RESTIC_PASSWORD; echo
          export RESTIC_PASSWORD
        fi
        rm -rf /tmp/dotnix-restore
        restic restore latest --host "$src" --include /persist/.backup/var/lib/sbctl \
          --target /tmp/dotnix-restore || return 1
        cp -a /tmp/dotnix-restore/persist/.backup/var/lib/sbctl /var/lib/
        rm -rf /tmp/dotnix-restore /tmp/dotnix-rclone.conf
      }

      rm -rf /var/lib/sbctl
      mkdir -p /var/lib
      case ''${1:-} in
        ssh) from_ssh ;;
        backup) [ -n "''${2:-}" ] || usage; from_backup "$2" ;;
        new) sbctl create-keys >/dev/null ;;
        *) usage ;;
      esac
      [ -f /var/lib/sbctl/keys/db/db.key ] || { echo "no keys came" >&2; exit 1; }
      echo "keys in /var/lib/sbctl"
    '';
  };

  install = pkgs.writeShellApplication {
    name = "dotnix-install";
    runtimeInputs = with pkgs; [
      coreutils
      util-linux
      cryptsetup
      gptfdisk
      parted
      dosfstools
      btrfs-progs
      e2fsprogs
      efibootmgr
      gnugrep
      gnused
      gawk
      nixos-install-tools
      nix
      mkpasswd
      git
      sbctl
      keys
      nixos-facter
      jq
      # the build's progress, as nh shows it
      nix-output-monitor
      # what it writes passes the flake's own checks (dotnix-adopt commits it)
      deadnix
      nixfmt
    ];
    text = ''
      bold=$'\e[1m' red=$'\e[31m' off=$'\e[0m'
      die() { echo "''${red}$*''${off}" >&2; exit 1; }
      ask() { local a; read -rp "$1 " a; echo "''${a:-$2}"; }

      check_disk() {
        local target=$1 mounts
        [ -b "$target" ] && [ "$(lsblk -dnro TYPE "$target")" = disk ] || die "choose a whole disk: $target"
        [ "$(lsblk -dnro RO "$target")" = 0 ] || die "read-only disk: $target"
        mounts=$(lsblk -nrpo MOUNTPOINTS "$target") || die "cannot inspect $target"
        [[ ! $mounts =~ [^[:space:]] ]] || die "$target has mounted filesystems or active swap: $mounts"
      }

      if [ "$#" -gt 0 ]; then
        [ "$#" = 2 ] && [ "$1" = --check ] || die "usage: dotnix-install [--check DISK]"
        check_disk "$2"
        lsblk -dpno NAME,SIZE,MODEL,TRAN "$2"
        [ -d /sys/firmware/efi ] || die "Boot this machine in UEFI mode."
        echo "Writable whole disk, no mounts or swap. No changes made."
        exit 0
      fi

      [ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
      # (the directory it was started in may be one it replaces)
      cd /
      [ -d /sys/firmware/efi ] || die "Boot this machine in UEFI mode (dotnix boots with GRUB EFI)."

      echo "''${bold}dotnix install''${off}: this setup on this machine. ''${red}The chosen disk is erased.''${off}"
      echo

      # the disks, without the one this ISO runs from
      live=$(lsblk -no PKNAME "$(findmnt -no SOURCE /iso 2>/dev/null || true)" 2>/dev/null || true)
      echo "Disks:"
      # (no loop devices, CD drives or zram swap)
      lsblk -dpno NAME,SIZE,MODEL,TRAN -e 7,11 | grep -v "^/dev/''${live:-none} \|^/dev/zram" | sed 's/^/  /'
      disk=$(ask "Disk to install on (e.g. /dev/nvme0n1):" "")
      disk=$(readlink -e "$disk") || die "disk not found"
      check_disk "$disk"
      [ "$disk" != "/dev/$live" ] || die "that is the USB this ISO runs from"

      # beside another OS: only the free space of the disk, the rest untouched
      dual=false winuuid=""
      echo
      echo "Where on $disk:"
      echo "  1) the whole disk, erased (default)"
      echo "  2) the free space, beside what is installed (Windows): nothing existing is touched"
      layout=$(ask "Choice [1]:" 1)
      [[ $layout = 1 || $layout = 2 ]] || die "choose 1 or 2"
      if [ "$layout" = 2 ]; then
        dual=true
        ss=$(blockdev --getss "$disk")
        first=$(sgdisk -F "$disk" | tail -n 1)
        last=$(sgdisk -E "$disk" | tail -n 1)
        [ ! -e /dev/disk/by-partlabel/dotnix-luks ] || die "this machine has dotnix partitions already: remove them first (or install on the whole disk)"
        freegib=$(( (last - first + 1) * ss / 1073741824 ))
        echo "Largest free space: ''${freegib} GiB (shrink the Windows partition first, leave it unallocated)"
        # the Windows EFI partition: the one with its boot manager
        while read -r p t; do
          [ "$t" = c12a7328-f81f-11d2-ba4b-00a0c93ec93b ] || continue
          mkdir -p /tmp/dotnix-winesp
          if mount -o ro "$p" /tmp/dotnix-winesp 2>/dev/null; then
            if [ -e /tmp/dotnix-winesp/EFI/Microsoft/Boot/bootmgfw.efi ]; then
              winuuid=$(lsblk -no PARTUUID "$p")
            fi
            umount /tmp/dotnix-winesp
          fi
        done < <(lsblk -nrpo PATH,PARTTYPE "$disk")
        if [ -n "$winuuid" ]; then
          echo "Windows found: its boot entry goes in the menu (EFI partition $winuuid)"
        else
          echo "''${red}no Windows boot manager found on $disk: no Windows entry in the menu''${off}"
        fi
      fi

      host=$(ask "Name of this machine [dotnix]:" dotnix)
      [[ $host =~ ^[a-z][a-z0-9-]*$ ]] || die "use lowercase letters, digits and -"
      # a host of the flake again (a new disk, or the same one wiped): its
      # configuration as it is, and from this install only hosts/<host>/install.nix
      # (disk, password, Secure Boot) and its hardware files
      reinstall=false
      if [ -e "${src}/hosts/$host" ]; then
        grep -q '\./install\.nix' "${src}/hosts/$host/default.nix" ||
          die "hosts/$host is in the flake but doesn't import ./install.nix: pick another name"
        echo "hosts/$host is in the flake: it is installed again here, its configuration as it is."
        [ "$(ask "Reinstall $host? [y/N]" n)" = y ] || die "cancelled"
        reinstall=true
      fi

      if [ "$reinstall" = false ]; then
        echo
        echo "Root filesystem:"
        echo "  1) impermanence, like te: / is wiped at every boot, state in /persist (default)"
        echo "  2) persistent: / keeps what is written to it"
        case $(ask "Choice [1]:" 1) in
          2) impermanence=false ;;
          *) impermanence=true ;;
        esac
      fi

      ram=$(awk '/MemTotal/ { printf "%d", $2 / 1048576 + 0.5 }' /proc/meminfo)
      swap=$(ask "Swap in GiB [$ram]:" "$ram")
      [[ $swap =~ ^[0-9]+$ ]] || die "not a number: $swap"
      if [ "$dual" = false ]; then freegib=$(( $(blockdev --getsize64 "$disk") / 1073741824 )); fi
      if [ $((freegib - swap - 1)) -lt 40 ]; then
        die "the free space (''${freegib} GiB) is too small: swap and the EFI partition take $((swap + 1)) GiB, the system wants at least 40 more"
      fi

      while :; do
        read -rsp "Disk encryption password: " pw; echo
        read -rsp "Again: " pw2; echo
        [ -n "$pw" ] && [ "$pw" = "$pw2" ] && break
        echo "''${red}empty or different, again''${off}"
      done
      while :; do
        read -rsp "Password of ${username} (empty keeps the default, weakPass): " upw; echo
        [ -z "$upw" ] && break
        read -rsp "Again: " upw2; echo
        [ "$upw" = "$upw2" ] && break
        echo "''${red}different, again''${off}"
      done

      # Secure Boot, with the firmware in Setup Mode (its keys cleared): keys
      # in the live /var/lib/sbctl (dotnix-sbctl-keys), then on the new disk;
      # enrolled at the end
      setup_mode() {
        local v
        v=$(od -An -t u1 /sys/firmware/efi/efivars/SetupMode-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null || true)
        [ "''${v##* }" = 1 ]
      }
      secure=false
      if setup_mode; then
        echo
        echo "Secure Boot (the firmware is in Setup Mode), with:"
        echo "  1) the keys of another machine, over SSH: one set everywhere, a signed stick boots on all (default)"
        echo "  2) the keys of another machine, from its backup (Proton Drive)"
        echo "  3) new keys, for this machine only"
        echo "  4) no Secure Boot"
        choice=$(ask "Choice [1]:" 1)
        case $choice in
          2) dotnix-sbctl-keys backup "$(ask "Machine whose backup has them [te]:" te)" || true ;;
          3) dotnix-sbctl-keys new || true ;;
          4) ;;
          *) dotnix-sbctl-keys ssh || true ;;
        esac
        if [ -f /var/lib/sbctl/keys/db/db.key ]; then
          secure=true
        elif [ "$choice" != 4 ]; then
          echo "''${red}no keys: installing without Secure Boot''${off}"
        fi
      fi

      # what this machine has (nixos-facter), without serial numbers (the
      # flake is public): hosts/<host>/facter.json, which lib/facter.nix turns
      # into kernel modules, firmware and nixos-hardware's modules from the
      # first rebuild on (the ISO carries a host without them)
      nixos-facter -o /tmp/dotnix-facter.json 2>/dev/null
      # (and the device names made of them: /dev/disk/by-id, by-path)
      facts=$(jq 'walk(if type == "object" then del(.serial, .uuid, .asset_tag)
        elif type == "array" then map(select(type != "string" or (test("^/dev/disk/by-(id|path)/") | not)))
        else . end)' /tmp/dotnix-facter.json)
      rm -f /tmp/dotnix-facter.json
      hw=$(jq -r '[(.hardware.cpu[0].vendor_name // empty), (.hardware.graphics_card[]?.vendor.name),
        (.smbios.chassis[0].chassis_type.name // empty)] | join(", ")' <<<"$facts")
      echo
      echo "Hardware: $hw"
      [ "$secure" = false ] || echo "Secure Boot: Limine, signed with the keys of /var/lib/sbctl"
      if [ "$reinstall" = true ]; then
        echo "''${bold}$disk''${off} ($(lsblk -dno SIZE "$disk")) will be ''${red}$([ "$dual" = true ] && echo "used in its free space" || echo erased)''${off}: $host again, swap ''${swap}G"
      else
        echo "''${bold}$disk''${off} ($(lsblk -dno SIZE "$disk")) will be ''${red}$([ "$dual" = true ] && echo "used in its free space" || echo erased)''${off}: host $host, impermanence $impermanence, swap ''${swap}G"
      fi
      if [ "$dual" = true ]; then
        echo "''${bold}Only the free space of $disk''${off} is used (3 new partitions: dotnix-efi, dotnix-swap, dotnix-luks): the others stay as they are"
      fi
      [ "$(ask "Type the disk path again to go on:" "")" = "$disk" ] || die "cancelled"

      check_disk "$disk"

      # the live session's heavy services, out of the way of nix (the live
      # system lives in RAM; evaluating the flake alone takes some GB)
      systemctl stop ollama open-webui docker.socket docker waydroid-container 2>/dev/null || true

      # the flake, with a host for this machine (its disk: system/storage/disk.nix)
      # (not /tmp/dotnix: where a copy of the flake this runs from may be)
      flake=/tmp/dotnix-install
      rm -rf "$flake"
      cp -r ${src}/. "$flake"
      chmod -R u+w "$flake"
      mkdir -p "$flake/hosts/$host"
      # (the disk by its kernel name: only formatting it, here and now, reads
      # it; the installed host finds its partitions by label. A by-id name
      # would put its serial number in the public flake)

      # the login password as a hash in /persist, outside the flake; none keeps weakPass
      password="core.user.passwordFile = null;" passwd=""
      if [ -n "$upw" ]; then
        passwd=$(printf '%s' "$upw" | mkpasswd -m yescrypt -s)
        # over the secrets/ one, which a new host can't decrypt yet
        password="core.user.passwordFile = \"/persist/secrets/${username}.passwd\";"
      fi
      unset upw upw2
      # the disk's password for disko, in RAM until it is formatted
      trap 'shred -u /tmp/dotnix-luks.key 2>/dev/null || true' EXIT
      ( umask 077; printf '%s' "$pw" > /tmp/dotnix-luks.key )
      unset pw pw2

      # what it does from here, shown as it goes: no password past this point
      set -x
      swapoff /dev/disk/by-partlabel/dotnix-swap 2>/dev/null || true
      umount -R /mnt 2>/dev/null || true
      cryptsetup close enc 2>/dev/null || true

      # Limine with Secure Boot, and/or beside Windows (its menu entry)
      secureboot=""
      if [ "$secure" = true ] || [ "$dual" = true ]; then
        bootcfg='loader = "limine";'
        if [ "$secure" = true ]; then
          bootcfg="$bootcfg secureBoot.enable = true;"
          # a TPM 2.0: the disk opens with it and a PIN too (dotnix-firstboot
          # enrolls it, once Secure Boot is on)
          if [ "$(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null)" = 2 ]; then
            bootcfg="$bootcfg tpm2.enable = true;"
          fi
        fi
        if [ -n "$winuuid" ]; then
          bootcfg="$bootcfg windows = \"$winuuid\";"
        fi
        secureboot="core.boot = { $bootcfg };"
      fi
      # generated once the disk is mounted
      echo "{ }" > "$flake/hosts/$host/hardware-configuration.nix"
      echo "{ }" > "$flake/hosts/$host/hardware.nix"
      if [ "$reinstall" = true ]; then
        # (dotnix-firstboot waits until upstream has this very file: dotnix-adopt)
        cat > "$flake/hosts/$host/install.nix" <<EOF
      # $host: what dotnix-install wrote for this machine on $(date +%F), on $disk
      {
        dotnix = {
          $password
          $secureboot
          # its home, the first time (then \`nh home switch\`)
          core.homeActivation.enable = true;
          storage.disk = {
            device = "$disk";
            swapSize = "''${swap}G";
          };
        };
      }
      EOF
        impermanence=$(nix eval --json "path:$flake#nixosConfigurations.$host.config.dotnix.storage.impermanence.enable")
      else
      cat > "$flake/hosts/$host/default.nix" <<EOF
      # $host: installed by dotnix-install on $(date +%F)
      {
        imports = [
          ../common.nix
          ./hardware-configuration.nix
          ./hardware.nix
        ];

        networking.hostName = "$host";

        dotnix = {
          $password
          $secureboot
          # its home, the first time (then \`nh home switch\`)
          core.homeActivation.enable = true;
          hardware.keyboard.layout = "br";
          storage = {
            disk = {
              enable = true;
              device = "$disk";
              swapSize = "''${swap}G";
            };
            impermanence.enable = $impermanence;
            snapshots.enable = true;
            # Proton Drive: \`backup setup\` once
            backup = {
              enable = true;
              cacheDir = "/var/lib/nodatacow/backup";
            };
          };
        };

        # the release it was installed with; do not change
        system.stateVersion = "${lib.trivial.release}";
      }
      EOF
      fi

      if [ "$dual" = true ]; then
        # only new partitions in the free space, formatted as system/storage/disk.nix
        # wants them (the same labels, LUKS and subvolumes); nothing else is touched
        ${mountAll}
        sgdisk -n "0:$first:+1G" -t 0:EF00 -c 0:dotnix-efi "$disk"
        sgdisk -n "0:0:+''${swap}G" -t 0:8200 -c 0:dotnix-swap "$disk"
        sgdisk -n 0:0:0 -t 0:8309 -c 0:dotnix-luks "$disk"
        partprobe "$disk" || true
        udevadm settle
        for l in efi swap luks; do
          for _ in $(seq 20); do [ -b /dev/disk/by-partlabel/dotnix-$l ] && break; sleep 0.5; done
          [ -b /dev/disk/by-partlabel/dotnix-$l ] || die "dotnix-$l did not show up"
        done
        mkfs.vfat -F 32 -n BOOT /dev/disk/by-partlabel/dotnix-efi
        cryptsetup luksFormat --batch-mode --type luks2 --label dotnix \
          --key-file /tmp/dotnix-luks.key /dev/disk/by-partlabel/dotnix-luks
        cryptsetup open --allow-discards --key-file /tmp/dotnix-luks.key /dev/disk/by-partlabel/dotnix-luks enc
        mkfs.btrfs -f -L dotnix /dev/mapper/enc
        top=$(mktemp -d)
        mount -o subvol=/ /dev/mapper/enc "$top"
        for v in root home nix persist log nodatacow; do btrfs subvolume create "$top/$v"; done
        chattr +C "$top/nodatacow"
        mkdir -p "$top"/nodatacow/{docker,flatpak,waydroid,cloudflare-warp,bitcoind}
        if [ "$impermanence" = true ]; then btrfs subvolume snapshot -r "$top/root" "$top/root-blank"; fi
        umount "$top"
        rmdir "$top"
        mount_all
      else
        # erase, partition, encrypt and mount on /mnt
        format=$(nix build --no-link --print-out-paths "path:$flake#nixosConfigurations.$host.config.system.build.destroyFormatMount")
        "$format/bin/disko-destroy-format-mount" --yes-wipe-all-disks
      fi
      shred -u /tmp/dotnix-luks.key
      # room for the install: the live system runs from RAM
      mkswap /dev/disk/by-partlabel/dotnix-swap
      swapon /dev/disk/by-partlabel/dotnix-swap

      # the keys first: Limine is signed while installing
      if [ "$secure" = true ]; then
        if [ "$impermanence" = true ]; then keys=/mnt/persist/var/lib; else keys=/mnt/var/lib; fi
        mkdir -p "$keys"
        cp -a /var/lib/sbctl "$keys/"
        chmod 700 "$keys/sbctl"
      fi

      nixos-generate-config --root /mnt --no-filesystems --show-hardware-config 2>/dev/null > "$flake/hosts/$host/hardware-configuration.nix"
      if [ -n "$passwd" ]; then
        mkdir -p /mnt/persist/secrets
        printf '%s\n' "$passwd" > /mnt/persist/secrets/${username}.passwd
        chmod 600 /mnt/persist/secrets/${username}.passwd
      fi
      mkdir -p /mnt/home/${username}
      mv "$flake" /mnt/home/${username}/dotnix
      flake=/mnt/home/${username}/dotnix

      # the system, built straight into the new disk's store, its progress on
      # screen: first from this ISO's store alone (iso/live.nix holds what a
      # host like this needs, even what's marked to be built locally), so no
      # query goes out; what it lacks, then, from the caches online
      system_build() {
        nix build --store /mnt --no-link --out-link /tmp/dotnix-system \
          --option always-allow-substitutes true --extra-substituters "auto?trusted=1" \
          "path:$flake#nixosConfigurations.$host.config.system.build.toplevel" \
          "$@" --log-format internal-json -v |& nom --json
      }
      set +x
      if ! system_build --option substituters "auto?trusted=1"; then
        echo "''${bold}This ISO lacks part of $host: the rest comes from the caches online.''${off}"
        system_build --option connect-timeout 5 ||
          die "Building $host failed: offline, the ISO lacks part of it; connect and run dotnix-install again"
      fi
      set -x
      nixos-install --system "$(readlink /tmp/dotnix-system)" --no-root-passwd --no-channel-copy
      rm -f /tmp/dotnix-system

      printf '%s\n' "$facts" > "$flake/hosts/$host/facter.json"
      cat > "$flake/hosts/$host/hardware.nix" <<EOF
      # what nixos-facter found here (facter.json; serial numbers left out)
      { dotlib, ... }:
      {
        imports = [ (dotlib.facter ./facter.json) ];
      }
      EOF
      # as the flake's pre-commit hooks want them (dotnix-adopt commits these)
      deadnix --edit --quiet "$flake/hosts/$host"
      nixfmt "$flake/hosts/$host"/*.nix
      # a checkout again (the flake is a store copy): offline, nothing fetched yet
      git -C "$flake" init -q -b main
      git -C "$flake" remote add origin https://github.com/zbioe/dotnix.git
      git -C "$flake" add -A
      # the first rebuild, by itself once online (system/core/home-activation.nix)
      touch "$flake/.git/dotnix-firstboot"
      chown -R 1000:100 /mnt/home/${username}

      # beside Windows: NixOS first in the firmware's boot order (Limine's menu
      # then offers Windows), or the machine would keep booting Windows
      if [ "$dual" = true ]; then
        efipart=$(readlink -f /dev/disk/by-partlabel/dotnix-efi)
        efibootmgr -q -c -d "$disk" -p "$(cat "/sys/class/block/''${efipart##*/}/partition")" \
          -L NixOS -l '\EFI\BOOT\BOOTX64.EFI' || echo "''${red}no firmware entry: pick NixOS in the firmware's boot menu''${off}"
      fi

      # last: once the firmware has keys it may refuse this unsigned ISO
      if [ "$secure" = true ] && setup_mode; then
        sbctl enroll-keys --microsoft || echo "''${red}the firmware didn't take the keys: sbctl enroll-keys --microsoft once booted''${off}"
      fi
      set +x

      echo
      if [ "$reinstall" = true ]; then
        echo
        echo "''${bold}Done.''${off} Remove the USB and reboot. hosts/$host/install.nix and its hardware files are new;"
        echo "Once it boots, online:"
        echo "  1. on a machine with your age key (te): dotnix-adopt ADDRESS-OF-$host: it takes"
        echo "     those files and $host's new SSH key into secrets/, then push"
        echo "  2. here, nothing: the first rebuild waits for that, then asks for a reboot"
        echo "  3. backup restore, if you want your files back"
        exit 0
      fi
      echo "''${bold}Done.''${off} Remove the USB and reboot. The flake is in ~/dotnix (hosts/$host);"
      echo "Once it boots, online:"
      echo "  1. on a machine with your age key (te): dotnix-adopt ADDRESS-OF-$host, unless"
      echo "     it is running already (hosts/$host and its key for secrets/, pushed)"
      echo "  2. here, nothing: the first rebuild runs by itself once hosts/$host is upstream"
      echo "     (with hosts/$host/hardware.nix: $hw), then asks for a reboot;"
      echo "     dotnix-firstboot does it right away"
      echo "  3. backup setup, and restore your files from it"
      if [ "$secure" = true ]; then
        echo "Secure Boot: turn it on in the firmware setup now (the keys are enrolled)."
      else
        echo "Secure Boot: see README (Secure Boot and TPM); the firmware needs Setup Mode."
      fi
    '';
  };

  mount = pkgs.writeShellApplication {
    name = "dotnix-mount";
    runtimeInputs = with pkgs; [
      coreutils
      util-linux
      cryptsetup
      btrfs-progs
      nixos-install-tools
    ];
    text = ''
      [ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
      luks=''${1:-/dev/disk/by-partlabel/dotnix-luks}
      [ -b "$luks" ] || {
        echo "no $luks; pass the LUKS partition: dotnix-mount /dev/nvme0n1p3"
        exit 1
      }
      [ -e /dev/mapper/enc ] || cryptsetup open "$luks" enc
      mkdir -p /mnt
      ${mountAll}
      mount_all
      echo "mounted on /mnt; a shell inside the installed system: nixos-enter --root /mnt"
    '';
  };
in
{
  inherit keys install mount;
}
