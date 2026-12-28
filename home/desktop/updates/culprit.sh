# The input to hold back after a failed build: the one that names a derivation
# whose own build failed (not one that only missed a dependency), as noctalia
# does noctalia-5.8.0. nixpkgs and home-manager are never it: everything else
# is built on them.
#   culprit BUILD_LOG INPUT...
culprit() {
  local log=$1 drv i
  shift
  while read -r drv; do
    for i in "$@"; do
      case "$i" in nixpkgs* | home) continue ;; esac
      if [ "$drv" = "$i" ] || [[ $drv == "$i"-* ]]; then
        echo "$i"
        return 0
      fi
    done
  done < <(awk '
    /Cannot build .*\.drv/ {
      name = $0
      sub(/.*\/nix\/store\/[a-z0-9]+-/, "", name)
      sub(/\.drv.*/, "", name)
      next
    }
    /Reason: builder failed/ && name != "" { print name }
    { name = "" }' "$log")
  return 1
}
