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

# held back after a failed build: the input that failed itself, not what
# depends on it, and never what everything else is built on
source "$2"
cat > build.log <<'LOG'
error: Cannot build '/nix/store/w7ibymx921zrnl64n4kqafkxfnbvpvv5-noctalia-5.8.0.drv'.
       Reason: builder failed with exit code 1.
error: Cannot build '/nix/store/r8fq2kxqxrafm1rbzaky84i42b24llfa-home-manager-path.drv'.
       Reason: 1 dependency failed.
LOG
test "$(culprit build.log home nixpkgs mango noctalia)" = noctalia
if culprit build.log home nixpkgs mango; then exit 1; fi
cat > build.log <<'LOG'
error: Cannot build '/nix/store/r8fq2kxqxrafm1rbzaky84i42b24llfa-home-manager-path.drv'.
       Reason: builder failed with exit code 25.
LOG
if culprit build.log home nixpkgs noctalia; then exit 1; fi

# the CI's lock over ours: newer inputs come in, a newer one of ours and those
# on hold stay, and one only we have is left for nix to add
source "$3"
input() { printf '{"locked":{"lastModified":%s,"rev":"%s"},"original":{"repo":"%s"}}' "$1" "$2" "$2"; }
lock() { printf '{"nodes":{"root":{"inputs":%s},%s}}' "$1" "$2"; }
lock '{"nixpkgs":"nixpkgs","chix":"chix","mango":"mango_2","ours":"ours"}' \
  "\"nixpkgs\":$(input 10 old),\"chix\":$(input 30 pushed),\"mango_2\":$(input 10 held),\"ours\":$(input 5 ours)" > ours.lock
lock '{"nixpkgs":"nixpkgs","chix":"chix","mango":"mango"}' \
  "\"nixpkgs\":$(input 20 new),\"chix\":$(input 20 older),\"mango\":$(input 20 newer)" > ci.lock
ci_lock ci.lock ours.lock "mango" > merged.lock
test "$(jq -r '[.nodes[.nodes.root.inputs[]].locked.rev] | join(",")' merged.lock)" = new,pushed,held
if ci_lock /dev/null ours.lock "" | jq -e .nodes; then exit 1; fi
