{ pkgs, unstable }:
pkgs.writeShellApplication {
  name = "mermaid";
  runtimeInputs = [
    (pkgs.mermaid-cli.override { inherit (unstable) chromium; })
    pkgs.chafa
    pkgs.imagemagick
    pkgs.tmux
    pkgs.wl-clipboard
  ];
  text = ''
    exec ${pkgs.python3}/bin/python3 -I ${./mermaid.py} "$@"
  '';
}
