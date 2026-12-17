{ unstable }:
unstable.codex.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [ ./patches/codex-mermaid.patch ];
})
