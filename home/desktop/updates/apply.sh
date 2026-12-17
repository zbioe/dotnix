recover() {
  local previous=$1 reason=$2
  echo activation-failed > "$state/result"
  rm -f "$state/pending-system"
  if cmp -s "$flake/flake.lock" "$state/ready.lock" && cmp -s "$flake/flake.nix" "$state/ready.flake.nix"; then
    cp "$state/previous.lock" "$flake/flake.lock"
    cp "$state/previous.flake.nix" "$flake/flake.nix"
  fi
  if [ -z "$previous" ] || ! "$previous/activate" >> "$state/apply.log" 2>&1; then
    reason="$reason. Home recovery needs attention"
  fi
  say "$reason"
  notify_send -u critical "Update failed" "$reason"
}

apply() {
  if [ ! -e "$state/ready" ]; then
    echo "nothing ready (flake-updates check)"
    return 1
  fi
  if ! sha256sum "$flake/flake.nix" "$flake/flake.lock" | cut -d' ' -f1 | cmp -s - "$state/ready.base"; then
    echo "flake inputs changed since the update was built: checking again"
    rm -f "$state/ready"
    check
    return 0
  fi
  cp "$flake/flake.lock" "$state/previous.lock"
  cp "$flake/flake.nix" "$state/previous.flake.nix"
  cp "$state/ready.lock" "$flake/flake.lock"
  # (a version moved there too: proton-pass)
  cmp -s "$state/ready.flake.nix" "$flake/flake.nix" || cp "$state/ready.flake.nix" "$flake/flake.nix"
  rm -f "$state/ready"
  if [ "${1:-}" = --auto ]; then
    # home now, system at the next boot (system/core/updates.nix)
    local previous
    previous=$(readlink -e "$HOME/.local/state/nix/profiles/home-manager") || previous=""
    if ! "$state/home/activate" > "$state/apply.log" 2>&1; then
      recover "$previous" "Home Manager activation failed"
      return 1
    fi
    readlink -f "$state/system" > "$state/pending-system"
    if systemctl start dotnix-update-boot.service; then
      echo pending-boot > "$state/result"
      say "applied: home now, system at the next boot"
      notify_send -u low "Update applied" "Home updated; the system switches at the next boot"
    else
      recover "$previous" "Could not set the next boot (journalctl -u dotnix-update-boot)"
      return 1
    fi
  else
    say "applying (rebuild)"
    echo applying > "$state/result"
    exec rebuild
  fi
}
