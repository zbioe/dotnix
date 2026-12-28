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

# Proton's own build, whose layout moves between versions
proton_pass=$(nix eval --raw .#nixosConfigurations.te.config.environment.systemPackages --apply \
  'ps: (builtins.head (builtins.filter
    (p: builtins.match "proton-pass-[0-9].*" (p.name or "") != null) ps)).drvPath')

# chix's lc0 (with BLAS), without the networks beside it: only downloaded
engines=$(nix eval --raw .#nixosConfigurations.te.config.dotnix.packages.games.chess.engines.drvPath)
lc0=$(nix-store -qR "$engines" | grep -E '/[a-z0-9]{32}-lc0-[0-9.]+\.drv$')

nix build -L --no-link --print-out-paths \
  .#homeConfigurations.te.config.programs.noctalia.package \
  .#nixosConfigurations.te.config.programs.mango.package \
  "$lc0^out" \
  "$proton_pass^out" \
  "${ours[@]}"
