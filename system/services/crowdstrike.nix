# CrowdStrike Falcon Sensor (required by Kolide / 1Password Device Trust).
# Runs unmodified binaries in /opt/CrowdStrike via nix-ld with the eBPF
# backend, keeping /opt/CrowdStrike writable and persisted so falconstore,
# channel files and sensor self-updates survive reboots.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotnix.services.crowdstrike;
  version = "7.35.0-18803";
  debName = "falcon-sensor_${version}_amd64.deb";

  falconSensor = pkgs.stdenvNoCC.mkDerivation {
    pname = "falcon-sensor";
    inherit version;

    src = pkgs.requireFile {
      name = debName;
      sha256 = "0qbaqnf9xg4n3pr6v1yv289kk0r13blxyzm2dwqcwjadn4hk6h0x";
      message = ''
        CrowdStrike Falcon Sensor is proprietary. Download the Ubuntu/Debian amd64 .deb
        from your organization and add it to the Nix store:
          cp <downloaded.deb> /tmp/${debName}
          nix-store --realise --add-root ~/.local/state/nix/gcroots-manual/falcon-sensor.deb \
            $(nix-store --add-fixed sha256 /tmp/${debName})
        (the root keeps it: only the build uses it, so a store cleanup would drop
        it, and it can't be downloaded again)
      '';
    };

    nativeBuildInputs = [ pkgs.dpkg ];
    dontUnpack = true;
    dontPatchELF = true;
    dontStrip = true;

    installPhase = ''
      mkdir -p $out
      dpkg-deb -x $src $out
    '';

    meta.license = lib.licenses.unfree;
  };

  prepare = pkgs.writeShellApplication {
    name = "falcon-sensor-prepare";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
    ];
    text = ''
      dir=/opt/CrowdStrike
      install -d -m 0750 "$dir"

      # Seed /opt/CrowdStrike on first run (kept writable for falconstore and
      # CrowdStrike's own channel/sensor updates).
      if [ ! -x "$dir/falcond" ]; then
        cp -a --no-preserve=ownership ${falconSensor}/opt/CrowdStrike/. "$dir/"
        chmod -R u+w "$dir"
      fi

      install -d -m 0750 \
        "$dir/Packages" \
        "$dir/Falcon4IT" "$dir/Falcon4IT/bin" "$dir/Falcon4IT/results" \
        "$dir/ASPM" "$dir/ASPM/bin" "$dir/ASPM/results" "$dir/ASPM/tmp"

      if ! "$dir/falconctl" -g --cid >/dev/null 2>&1; then
        cid=$(tr -d '[:space:]' < ${config.sops.secrets.crowdstrike-cid.path})
        "$dir/falconctl" -s --cid="$cid"
      fi

      if ! "$dir/falconctl" -g --backend 2>/dev/null | grep -q 'backend=bpf'; then
        "$dir/falconctl" -s --backend=bpf
      fi

      "$dir/falconctl" -g --cid >/dev/null
    '';
  };
in
{
  options.dotnix.services.crowdstrike.enable =
    lib.mkEnableOption "CrowdStrike Falcon Sensor (eBPF user-mode sensor)";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.dotnix.core.secrets.enable;
        message = "dotnix.services.crowdstrike: its CID is in secrets/ (core.secrets)";
      }
      {
        assertion = config.dotnix.core.compat.nixLd.enable;
        message = "dotnix.services.crowdstrike: requires nix-ld (dotnix.core.compat.nixLd)";
      }
    ];

    sops.secrets.crowdstrike-cid = {
      mode = "0400";
    };

    # libnl-3 / libnl-genl-3 alongside openssl and zlib already in compat.nix
    programs.nix-ld.libraries = [ pkgs.libnl ];

    # Keep proprietary binaries and their source .deb off the public cache
    dotnix.services.cache.skip = [
      "falcon-sensor"
      debName
    ];

    systemd.tmpfiles.rules = [ "d /opt/CrowdStrike 0750 root root -" ];

    environment.persistence = lib.mkIf config.dotnix.storage.impermanence.enable {
      "/persist".directories = [
        {
          directory = "/opt/CrowdStrike";
          user = "root";
          group = "root";
          mode = "0750";
        }
      ];
    };

    systemd.services.falcon-sensor = {
      description = "CrowdStrike Falcon Sensor";
      wantedBy = [ "multi-user.target" ];
      after = [ "local-fs.target" ];
      conflicts = [ "shutdown.target" ];
      before = [ "shutdown.target" ];
      path = with pkgs; [
        bash
        coreutils
        gawk
        gnugrep
        gnused
        iproute2
        iptables
        kmod
        nftables
        openssl
        procps
        util-linux
      ];
      serviceConfig = {
        Type = "forking";
        PIDFile = "/run/falcond.pid";
        ExecStartPre = lib.getExe prepare;
        ExecStart = "/opt/CrowdStrike/falcond";
        Restart = "on-failure";
        RestartSec = "5s";
        TimeoutStopSec = "60s";
        KillMode = "control-group";
        KillSignal = "SIGTERM";
        Delegate = true;
        Environment = [
          "NIX_LD_LIBRARY_PATH=/run/current-system/sw/share/nix-ld/lib"
        ];
      };
    };
  };
}
