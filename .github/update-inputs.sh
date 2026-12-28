#!/usr/bin/env bash
# The newest inputs that build: moves flake.nix and flake.lock to them. One
# that doesn't build is held back, named in ./held-back, and the rest tried
# again; fails when it can't tell which one it is
set -euo pipefail
# shellcheck source=/dev/null
source home/desktop/updates/culprit.sh
# shellcheck source=/dev/null
source home/desktop/updates/proton-pass.sh

tmp=$(mktemp -d)
cp flake.nix flake.lock "$tmp/"
: > held-back

# (run by an `if`, where bash doesn't stop at a failure on its own)
build() {
  .github/build-packages.sh || return 1
  # every host and home still evaluates
  local checks=() host hosts
  hosts=$(nix eval --json .#homeConfigurations --apply builtins.attrNames | jq -r '.[]') || return 1
  for host in $hosts; do
    checks+=(".#checks.x86_64-linux.system-$host" ".#checks.x86_64-linux.home-$host")
  done
  nix build -L --no-link "${checks[@]}"
}

# the inputs that moved since the lock we started from
moved() {
  jq -r --slurpfile old "$tmp/flake.lock" '
    . as $new | .nodes.root.inputs | to_entries[] | select(.value | type == "string")
    | select($old[0].nodes[$old[0].nodes.root.inputs[.key]].locked != $new.nodes[.value].locked) | .key' flake.lock
}

while true; do
  cp "$tmp/flake.nix" "$tmp/flake.lock" .
  mapfile -t inputs < <(jq -r '.nodes.root.inputs | keys[]' flake.lock | grep -vxFf held-back)
  grep -qx proton-pass held-back || newest_proton_pass flake.nix
  nix flake update "${inputs[@]}"
  mapfile -t new < <(moved)
  [ "${#new[@]}" -gt 0 ] || { echo "nothing new"; exit 0; }
  echo "trying: ${new[*]}"
  if build 2>&1 | tee "$tmp/build.log"; then exit 0; fi
  bad=$(culprit "$tmp/build.log" "${new[@]}") || { echo "::error::the newest inputs don't build"; exit 1; }
  echo "::warning::held back: $bad does not build"
  echo "$bad" >> held-back
done
