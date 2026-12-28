{
  config,
  pkgs,
  unstable,
  home-module,
  ...
}:
let
  users = [
    "root"
    config.dotnix.core.user.name
  ];
in
{
  imports = [
    ./substituters.nix
    ./nh.nix
  ];

  nixpkgs.config.allowUnfree = true;

  nix = {
    nixPath = [
      "nixpkgs=${pkgs.path}"
      "unstable=${unstable.path}"
      "home-manager=${home-module}"
    ];
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
        "pipe-operators"
      ];
      trusted-users = users;
      allowed-users = users;
      auto-optimise-store = true;
      builders-use-substitutes = true;
    };
    # (no keep-outputs: it kept the compilers and build inputs of everything
    # installed, some 40 GB)
    extraOptions = ''
      tarball-ttl = 900
    '';
  };
}
