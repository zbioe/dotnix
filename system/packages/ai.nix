{
  config,
  lib,
  pkgs,
  unstable,
  dotlib,
  ...
}:
let
  cfg = config.dotnix.packages.ai;

  # xAI's CLI updates itself from x.ai behind Nix's back unless told not to;
  # and only `grok`, without the generic `agent` alias the package adds
  grok = pkgs.symlinkJoin {
    name = "grok-${unstable.grok-build.version}";
    paths = [ unstable.grok-build ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm $out/bin/agent
      wrapProgram $out/bin/grok --set GROK_DISABLE_AUTOUPDATER 1
    '';
  };
in
{
  options.dotnix.packages.ai = dotlib.mkPackages "AI tools";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = dotlib.packagesOf cfg (
      with pkgs;
      [
        unstable.harbor-cli # local AI stacks
        unstable.claude-code # coding agent
        unstable.codex # OpenAI's coding agent (the Rust CLI)
        grok # xAI's coding agent (native, not the npm grok-cli)
        unstable.antigravity-cli # google coding agent
        unstable.zed-editor # editor with AI
        unstable.code-cursor # editor with AI
        unstable.antigravity-ide # editor with AI
        unstable.realesrgan-ncnn-vulkan # image upscaling
      ]
    );
  };
}
