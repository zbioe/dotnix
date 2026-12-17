# Exercise the TUI's flowchart fallback without rebuilding the whole CLI.
{ pkgs, codex }:
let
  width = pkgs.fetchurl {
    url = "https://static.crates.io/crates/unicode-width/unicode-width-0.2.1.crate";
    hash = "sha256-ShoHzH2zgQgzKE6NNyzNxtopdBY57McMnsEH3w+mFUw=";
  };
in
pkgs.runCommand "codex-mermaid-tests"
  {
    nativeBuildInputs = [
      pkgs.rustc
      pkgs.stdenv.cc
      pkgs.patch
    ];
  }
  ''
    cp -r ${codex.src}/codex-rs/mermaid .
    mkdir -p tui/src/markdown_render
    cp ${codex.src}/codex-rs/tui/src/markdown_render/mermaid.rs tui/src/markdown_render/
    chmod -R u+w mermaid tui
    patch -p1 < ${../overlays/patches/codex-mermaid.patch}
    tar -xzf ${width}
    rustc --edition 2021 --crate-type lib --crate-name unicode_width unicode-width-*/src/lib.rs
    rustc --edition 2024 --crate-type lib --crate-name codex_mermaid \
      --extern unicode_width=libunicode_width.rlib mermaid/src/lib.rs
    rustc --edition 2024 -L . --extern codex_mermaid=libcodex_mermaid.rlib \
      --crate-name preview ${./codex-mermaid.rs} -o preview
    ./preview
    touch "$out"
  ''
