# Claude Code with two accounts, each logged in once with /login: the work
# one in the folders listed in ~/.config/claude/work-dirs (one per line, kept
# out of the public flake), the personal one everywhere else
{
  config,
  lib,
  pkgs,
  unstable,
  dotlib,
  ...
}:
let
  dev = config.dotnix.dev;
  home = config.home.homeDirectory;
  workDir = "${home}/.claude-work";

  claude = pkgs.writeShellApplication {
    name = "claude";
    text = ''
      list=''${XDG_CONFIG_HOME:-$HOME/.config}/claude/work-dirs
      if [ -z "''${CLAUDE_CONFIG_DIR:-}" ] && [ -r "$list" ]; then
        while IFS= read -r dir; do
          dir=''${dir%/}
          [ -n "$dir" ] || continue
          case "$PWD/" in
            "$dir"/*)
              export CLAUDE_CONFIG_DIR=${workDir}
              break
              ;;
          esac
        done < "$list"
      fi
      exec ${lib.getExe unstable.claude-code} "$@"
    '';
  };
in
{
  options.dotnix.dev.claude.enable =
    dotlib.mkItem dev "Claude Code's work account in the work folders";

  config = lib.mkIf dev.claude.enable {
    # ahead of the system's claude in PATH
    home.packages = [ claude ];
    # the same global instructions for both accounts
    home.activation.claudeWorkInstructions = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      mkdir -p ${workDir}
      ln -sfn ${home}/.claude/CLAUDE.md ${workDir}/CLAUDE.md
    '';
  };
}
