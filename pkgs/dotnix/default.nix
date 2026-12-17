{ pkgs }:
pkgs.writeShellApplication {
  name = "dotnix";
  runtimeInputs = [ pkgs.systemd ];
  text = ''
    exec ${pkgs.python3}/bin/python3 -I ${./doctor.py} "$@"
  '';
}
