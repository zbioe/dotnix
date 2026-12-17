# Readers whose driver hangs after a cancelled read: libfprint's elanmoc
# (ELAN 04f3:0c8c on te) only cancels the USB transfer and leaves the sensor
# waiting for a finger, so it answers nothing more until fprintd restarts.
# A read is cancelled whenever the password wins (pam_either, the lock
# screen) or a prompt is dismissed; this restarts fprintd right after, so
# the next prompt takes the finger again.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotnix.hardware.fingerprint;

  guard = pkgs.writeShellApplication {
    name = "fprintd-reset-after-cancel";
    runtimeInputs = with pkgs; [
      systemd
      jq
    ];
    text = ''
      # what the reader's clients do: take it (Claim), start a read, get a
      # "done" status, stop or release it; and any bus connection gone (the
      # client killed mid-read, as pam_either does with the loser)
      events() {
        busctl monitor --system --json=short \
          --match "path_namespace='/net/reactivated/Fprint'" \
          --match "type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged'" |
          jq --unbuffered -r '
            if .member == "NameOwnerChanged" then
              (if .payload.data[2] == "" then "Gone \(.payload.data[0])" else empty end)
            elif .member == "VerifyStatus" then "Status \(.payload.data[1])"
            elif (.member // "") | test("^(Claim|Release|VerifyStart|VerifyStop)$") then "\(.member) \(.sender)"
            else empty end'
      }

      reset() {
        echo "fingerprint read cancelled ($1): restarting fprintd"
        systemctl restart fprintd.service || true
        reading=0 stopped=0 client=""
      }

      reading=0 stopped=0 client=""
      events | while read -r event arg; do
        [ "$event" = Gone ] || echo "$event $arg"
        case "$event" in
          Claim) client=$arg ;;
          VerifyStart) reading=1 stopped=0 ;;
          Status) if [ "$arg" = true ]; then reading=0; fi ;;
          VerifyStop) if [ "$reading" = 1 ]; then stopped=1; fi ;;
          Release) if [ "$stopped" = 1 ]; then reset "stopped"; else client=""; fi ;;
          Gone) if [ "$reading" = 1 ] && [ "$arg" = "$client" ]; then reset "client gone"; fi ;;
        esac
      done
      # the monitor ending is a failure: systemd starts it again
      exit 1
    '';
  };
in
{
  options.dotnix.hardware.fingerprint.resetAfterCancel.enable = lib.mkEnableOption ''
    restarting fprintd after a cancelled fingerprint read, for readers whose
    driver hangs then (elanmoc)
  '';

  config = lib.mkIf cfg.resetAfterCancel.enable {
    assertions = [
      {
        assertion = config.services.fprintd.enable;
        message = "dotnix.hardware.fingerprint.resetAfterCancel needs fprintd (a fingerprint reader)";
      }
    ];

    systemd.services.fprintd-reset-after-cancel = {
      description = "Restart fprintd after a cancelled fingerprint read";
      wantedBy = [ "multi-user.target" ];
      after = [ "dbus.service" ];
      serviceConfig = {
        ExecStart = lib.getExe guard;
        Restart = "always";
        RestartSec = 2;
      };
    };
  };
}
