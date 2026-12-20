# Fcitx stretches the middle of each image, preserving the rounded corners.
{
  pkgs,
  c,
  id,
}:
let
  margins = x: y: ''
    Left=${toString x}
    Right=${toString x}
    Top=${toString y}
    Bottom=${toString y}
  '';
  panel = name: ''
    [${name}]
    NormalColor=${c.base05}
    HighlightColor=${c.base07}

    [${name}/Background]
    Image=panel.png

    [${name}/Background/Margin]
    ${margins 12 12}
    [${name}/ContentMargin]
    ${margins 7 7}
    [${name}/TextMargin]
    ${margins 12 8}
    [${name}/Highlight]
    Image=selection.png

    [${name}/Highlight/Margin]
    ${margins 7 7}
  '';
  themeName = "dotnix-${id}";
in
pkgs.runCommandLocal "fcitx5-${themeName}" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
  mkdir -p "$out"
  cd "$out"
  magick -size 32x32 xc:none -fill '${c.base00}' -stroke '${c.base03}' \
    -draw 'roundrectangle 0.5,0.5 30.5,30.5 11,11' PNG32:panel.png
  tint=$(magick xc:'${c.base00}' -fill '${c.base0D}' -colorize 28% -format '%[pixel:p{0,0}]' info:)
  magick -size 20x20 xc:none -fill "$tint" -draw 'roundrectangle 0,0 19,19 6,6' PNG32:selection.png
  cp ${pkgs.fcitx5}/share/fcitx5/themes/default/{arrow,radio,prev,next}.png .
  cat > theme.conf <<'THEME'
  [Metadata]
  Name=${themeName}
  Version=1
  ScaleWithDPI=True

  ${panel "InputPanel"}
  [InputPanel/PrevPage]
  Image=prev.png
  [InputPanel/NextPage]
  Image=next.png

  ${panel "Menu"}
  [Menu/Separator]
  Color=${c.base03}
  [Menu/CheckBox]
  Image=radio.png
  [Menu/SubMenu]
  Image=arrow.png
  THEME
''
