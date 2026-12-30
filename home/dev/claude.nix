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
  # `claude update` rewrites ~/.local/bin/claude, so the wrapper lives in a
  # directory of its own, ahead of it in PATH
  wrapperDir = "${config.xdg.dataHome}/claude-wrapper/bin";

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
              # a token in the environment wins over the /login of the work account
              unset CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY
              break
              ;;
          esac
        done < "$list"
      fi
      # the native install, which updates itself; nixpkgs' when there is none.
      # Only a real version counts, so a link back to this script can't loop
      native=$(readlink -f "$HOME/.local/bin/claude" || true)
      case "$native" in
        "$HOME"/.local/share/claude/versions/*)
          [ -x "$native" ] && exec "$HOME/.local/bin/claude" "$@"
          ;;
      esac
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
    # and ahead of the native install's
    home.file."${wrapperDir}/claude".source = lib.getExe claude;
    home.sessionPath = lib.mkBefore [ wrapperDir ];
    # the same global instructions for both accounts
    home.activation.claudeWorkInstructions = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      mkdir -p ${workDir}
      ln -sfn ${home}/.claude/CLAUDE.md ${workDir}/CLAUDE.md
    '';
  };
}
