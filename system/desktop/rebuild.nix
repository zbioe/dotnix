# The root half of the desktop's System Update (home/desktop/rebuild): the
# user builds the system, then `dotnix-switch` activates it, authorized each
# time through polkit, so the shell's own dialog asks (fingerprint or
# password, pam_either: system/core/security.nix) instead of a terminal
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotnix.desktop.rebuild;
  path = "/run/current-system/sw/bin/dotnix-switch";

  switch = pkgs.writeShellApplication {
    name = "dotnix-switch";
    runtimeInputs = with pkgs; [
      coreutils
      config.nix.package
      systemd
      snapper
    ];
    text = ''
      system=''${1:-}
      # a NixOS system in the store, nothing else
      case "$system" in
        /nix/store/*) ;;
        *)
          echo "dotnix-switch: not a store path: $system" >&2
          exit 2
          ;;
      esac
      if [ ! -x "$system/bin/switch-to-configuration" ] || [ ! -e "$system/nixos-version" ]; then
        echo "dotnix-switch: not a NixOS system: $system" >&2
        exit 2
      fi

      # /persist as it was (system/storage/snapshots.nix); one that fails
      # does not stop the update
      if [ -e /etc/snapper/configs/persist ]; then
        echo "snapshot of /persist before the switch"
        snapper -c persist create -c number -d "before rebuild" || true
      fi

      nix-env --profile /nix/var/nix/profiles/system --set "$system"
      # in a unit of its own, as nixos-rebuild does: it finishes even if
      # what started it goes away during the switch
      exec systemd-run --wait --pipe --collect --quiet --service-type=exec \
        --unit=dotnix-switch-to-configuration \
        --setenv=LOCALE_ARCHIVE="''${LOCALE_ARCHIVE:-/run/current-system/sw/lib/locale/locale-archive}" \
        "$system/bin/switch-to-configuration" switch
    '';
  };

  policy = pkgs.writeTextDir "share/polkit-1/actions/dev.dotnix.switch.policy" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
      "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
    <policyconfig>
      <action id="dev.dotnix.switch">
        <description>Update the system</description>
        <message>System Update: authenticate to switch to the new system</message>
        <icon_name>system-software-update</icon_name>
        <defaults>
          <allow_any>no</allow_any>
          <allow_inactive>no</allow_inactive>
          <allow_active>auth_admin</allow_active>
        </defaults>
        <annotate key="org.freedesktop.policykit.exec.path">${path}</annotate>
      </action>
    </policyconfig>
  '';
in
{
  options.dotnix.desktop.rebuild.enable = lib.mkEnableOption ''
    `dotnix-switch` and its polkit action: the desktop's System Update
    activates the system it built after one authentication in the shell's
    dialog
  '';

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      switch
      policy
    ];
  };
}
