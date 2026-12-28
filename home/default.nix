{
  config,
  username,
  stateVersion,
  ...
}:

{
  imports = [
    ./secrets.nix
    ./shell
    ./editors
    ./desktop
    ./theme
    ./dev
    ./games
  ];

  home.username = username;
  home.homeDirectory = "/home/${username}";

  home.sessionPath = [
    "${config.home.homeDirectory}/.local/bin"
    "${config.home.homeDirectory}/bin"
    "${config.home.homeDirectory}/go/bin"
  ];

  home.sessionVariables = {
    EDITOR = "nvim";
    GOPATH = "${config.home.homeDirectory}/go";
    GOBIN = "${config.home.homeDirectory}/go/bin";
  };

  programs.home-manager.enable = true;

  # the desktop and its parts follow the host's choices (osConfig)
  dotnix = {
    theme.enable = true;
    shell = {
      fish.enable = true;
      bash.enable = true;
      zsh.enable = true;
      nushell.enable = true;
      starship.enable = true;
      direnv.enable = true;
      tmux.enable = true;
      cli.enable = true;
    };
    editors.emacs.enable = true;
    editors.nvim.enable = true;
    # the Lichess token: secrets/chess.yaml
    games.chess.lichess = {
      enable = true;
      user = "zbioe";
    };
    games.chess.chesscom.user = "zbioe";
    dev = {
      node.enable = true;
      opencode.enable = true;
      aiMemory.enable = true;
      # the work account in the work folders (~/.config/claude/work-dirs)
      claude.enable = true;
    };
    desktop = {
      terminals = {
        foot.enable = true;
        alacritty.enable = true;
        ghostty.enable = true;
        kitty.enable = true;
        default = "foot";
      };
      noctalia.enable = true;
      vpn = {
        enable = true;
        favorites = [
          "fastest"
          "BR"
          "US"
          "securecore"
        ];
      };
      wifi.enable = true;
      pass.enable = true;
      # built and tried by the CI first, so nothing is compiled here
      updates.ci = "zbioe/dotnix";
      rebuild.enable = true;
      # the leader menu (Super+D) and the launcher's /do, /bt, /f, /run
      command.enable = true;
      # do not disturb by itself, the next calendar event in the bar
      focus.enable = true;
      # at 80, 90 and 95% of the disk
      diskAlert.enable = true;
    };
  };

  # the release the home was first made with; do not change
  home.stateVersion = stateVersion;
}
