# Claude Code's theme (/theme, "dotnix"): the tokens of
# https://code.claude.com/docs/en/terminal-config#create-a-custom-theme
{
  pkgs,
  c,
  mix,
  mode,
}:
let
  # lighter pair of an accent, for the animated gradients
  shimmer = base: mix base "base07" 0.35;
in
pkgs.writeText "claude-theme.json" (
  builtins.toJSON {
    name = "dotnix";
    base = mode;
    overrides = {
      # `text` is also the background of inverted boxes (a link's address)
      text = c.base05;
      inverseText = c.base00;
      inactive = mix "base05" "base00" 0.22;
      inactiveShimmer = c.base05;
      subtle = mix "base05" "base00" 0.65;
      claude = c.base09;
      claudeShimmer = shimmer "base09";
      suggestion = c.base0D;
      permission = c.base0D;
      permissionShimmer = shimmer "base0D";
      remember = c.base0D;

      success = c.base0B;
      error = c.base08;
      warning = c.base0A;
      warningShimmer = shimmer "base0A";
      merged = c.base0E;

      promptBorder = c.base03;
      promptBorderShimmer = shimmer "base03";
      planMode = c.base0C;
      autoAccept = c.base0E;
      bashBorder = c.base0A;
      ide = c.base0D;
      fastMode = c.base09;
      fastModeShimmer = shimmer "base09";
      effortUltra = c.base0E;

      diffAdded = mix "base00" "base0B" 0.2;
      diffRemoved = mix "base00" "base08" 0.2;
      diffAddedDimmed = mix "base00" "base0B" 0.12;
      diffRemovedDimmed = mix "base00" "base08" 0.12;
      diffAddedWord = mix "base00" "base0B" 0.35;
      diffRemovedWord = mix "base00" "base08" 0.35;

      userMessageBackground = c.base01;
      userMessageBackgroundHover = c.base02;
      bashMessageBackgroundColor = c.base01;
      memoryBackgroundColor = c.base01;
      selectionBg = c.base02;
      composerSidebarBackground = c.base01;

      rate_limit_fill = c.base0D;
      rate_limit_empty = c.base02;
      briefLabelYou = c.base0D;
      briefLabelClaude = c.base09;

      red_FOR_SUBAGENTS_ONLY = c.base08;
      orange_FOR_SUBAGENTS_ONLY = c.base09;
      yellow_FOR_SUBAGENTS_ONLY = c.base0A;
      green_FOR_SUBAGENTS_ONLY = c.base0B;
      cyan_FOR_SUBAGENTS_ONLY = c.base0C;
      blue_FOR_SUBAGENTS_ONLY = c.base0D;
      purple_FOR_SUBAGENTS_ONLY = c.base0E;
      pink_FOR_SUBAGENTS_ONLY = mix "base08" "base0E" 0.5;
    };
  }
)
