# Upstream packages with our patches (home packages)
{ noctalia }:
_final: prev: {
  # OSC 50: `theme font` changes the font of open windows (tmux inside too)
  foot = prev.foot.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./patches/foot-osc50-font.patch ];
  });

  # don't wedge in VariantInProgress(Discarded) after a Cancelled test/apply
  shikane = prev.shikane.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./patches/shikane-discarded-restart.patch ];
  });

  noctalia-shell = noctalia.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./patches/noctalia-workspace-label-map.patch
      ./patches/noctalia-tray-menu.patch
      ./patches/noctalia-ctrl-h-backspace.patch
      ./patches/noctalia-glyph-override.patch
      # night light switch on the Monitor tab (the brightness widget opens it)
      ./patches/noctalia-monitor-nightlight.patch
      # the lock screen's password field: the accent ring while typing, red
      # after a wrong password
      ./patches/noctalia-lock-input-state.patch
      # the battery's charge limit values on the Power tab, next to UPower's
      # switch (dotnix-charge-limit-set, system/hardware/laptop.nix)
      ./patches/noctalia-charge-limit-values.patch
    ];
  });
}
