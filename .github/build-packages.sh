#!/usr/bin/env bash
# The packages of the hosts that no public cache has (ours, patched or too
# new), for the workflows that push them to zbioe.cachix.org
set -euo pipefail

names='ai-memory|foot|shikane|kdeconnect-kde'
mapfile -t ours < <(nix eval --raw .#homeConfigurations.te.config.home.packages --apply \
  "ps: builtins.concatStringsSep \"\n\" (map (p: p.drvPath + \"^out\") (builtins.filter
    (p: builtins.match \"($names)-.*\" (p.name or \"\") != null) ps))")
# one that isn't found would be compiled on the laptops instead
[ "${#ours[@]}" -eq 4 ] || {
  echo "found ${#ours[@]} of $names" >&2
  exit 1
}

nix build -L --no-link --print-out-paths \
  .#homeConfigurations.te.config.programs.noctalia.package \
  .#nixosConfigurations.te.config.programs.mango.package \
  "${ours[@]}"
