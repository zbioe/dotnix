# A frozen machine reboots itself and leaves its last kernel messages
# behind: the watchdogs turn a hard or soft lockup into a panic, the panic
# writes the log to the firmware (EFI pstore), and systemd-pstore copies it
# to /var/lib/systemd/pstore on the next boot (journalctl -b -1 shows it).
# A device's own crash report (devcoredump: amdgpu's on a GPU hang, with
# its rings and the guilty process) is saved to /var/lib/crash-dumps, and
# the journal reaches the disk within seconds, not minutes.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  dumps = "/var/lib/crash-dumps";

  # the report is kept by the kernel for 5 minutes, then dropped: copied
  # here, then released (a write frees it)
  saveDump = pkgs.writeShellScript "save-devcoredump" ''
    dev=/sys/class/devcoredump/$1
    [ -r "$dev/data" ] || exit 0
    ${pkgs.coreutils}/bin/mkdir -p ${dumps}
    driver=$(${pkgs.coreutils}/bin/basename "$(${pkgs.coreutils}/bin/readlink -f "$dev/failing_device/driver")" 2>/dev/null || echo device)
    out=${dumps}/$(${pkgs.coreutils}/bin/date +%Y%m%d-%H%M%S)-$driver-$1.txt
    ${pkgs.coreutils}/bin/cat "$dev/data" > "$out"
    echo 1 > "$dev/data"
    # the newest 50 only
    ${pkgs.coreutils}/bin/ls -1t ${dumps} | ${pkgs.gnugrep}/bin/grep -v "^incident-" | ${pkgs.coreutils}/bin/tail -n +51 |
      while read -r old; do ${pkgs.coreutils}/bin/rm -f "${dumps}/$old"; done
  '';
in
{
  options.dotnix.core.crashes.enable =
    lib.mkEnableOption "lockups rebooting the machine with their log kept, and device crash dumps saved";

  config = lib.mkIf config.dotnix.core.crashes.enable {
    boot.kernelParams = [
      "nmi_watchdog=1"
      "softlockup_panic=1"
      # back up 10 s after the panic, instead of waiting for the power button
      "panic=10"
    ];
    # (not a boot parameter on this kernel: it went to user space unread)
    boot.kernel.sysctl."kernel.hardlockup_panic" = 1;
    # TLP turns the lockup watchdog off to save power
    services.tlp.settings.NMI_WATCHDOG = lib.mkIf config.services.tlp.enable 1;

    systemd.services.dotnix-incident = {
      description = "Summarize kernel faults from the previous boot";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-journal-flush.service" ];
      path = [ pkgs.systemd ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.python3}/bin/python3 -I ${./incident.py}";
        StateDirectory = "crash-dumps";
        UMask = "0077";
        Nice = 19;
      };
    };

    services.udev.extraRules = ''
      SUBSYSTEM=="devcoredump", ACTION=="add", RUN+="${saveDump} %k"
    '';

    # what a freeze cuts off is the last seconds before it: written within
    # 5 s (default 5 min; only critical messages go at once)
    services.journald.extraConfig = ''
      SyncIntervalSec=5s
    '';

    environment.persistence."/persist".directories =
      lib.mkIf config.dotnix.storage.impermanence.enable
        [
          "/var/lib/systemd/pstore"
          dumps
        ];
  };
}
