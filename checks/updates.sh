set -euo pipefail
source "$1"
export HOME="$PWD/home"
state=$PWD/state
flake=$PWD/flake
mkdir -p "$state/home" "$state/system" "$flake" "$HOME/.local/state/nix/profiles/home-manager"
say() { echo "$*"; }
notify_send() { :; }
systemctl() { echo boot >> "$state/calls"; test "$scenario" = success; }
check() { echo recheck >> "$state/calls"; }
cat > "$state/home/activate" <<'SCRIPT'
#!/bin/sh
echo home >> "$state/calls"
test "$scenario" != home
SCRIPT
old="$HOME/.local/state/nix/profiles/home-manager/activate"
printf '%s\n' '#!/bin/sh' 'echo restore >> "$state/calls"' > "$old"
chmod +x "$old" "$state/home/activate"
export state scenario
for scenario in stale home boot success; do
  echo original > "$flake/flake.nix"
  echo original > "$flake/flake.lock"
  sha256sum "$flake/flake.nix" "$flake/flake.lock" | cut -d' ' -f1 > "$state/ready.base"
  echo updated > "$state/ready.lock"
  echo updated > "$state/ready.flake.nix"
  touch "$state/ready"
  : > "$state/calls"
  if [ "$scenario" = stale ]; then echo edit > "$flake/flake.lock"; fi
  rc=0
  apply --auto || rc=$?
  calls=$(paste -sd, "$state/calls")
  case "$scenario" in
    stale)
      test "$calls" = recheck
      grep -qx edit "$flake/flake.lock"
      ;;
    home|boot)
      test "$rc" = 1
      if [ "$scenario" = home ]; then test "$calls" = home,restore; else test "$calls" = home,boot,restore; fi
      grep -qx original "$flake/flake.lock"
      grep -qx original "$flake/flake.nix"
      grep -qx activation-failed "$state/result"
      test ! -e "$state/pending-system"
      ;;
    success)
      test "$rc" = 0
      test "$calls" = home,boot
      grep -qx updated "$flake/flake.lock"
      grep -qx pending-boot "$state/result"
      ;;
  esac
done
