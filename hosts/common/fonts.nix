{
  lib,
  pkgs,
  ...
}:
{
  fonts = {
    #Fonts support
    enableDefaultPackages = true;

    packages =
      with pkgs;
      [
        noto-fonts
        noto-fonts-color-emoji
        fira-code
        jetbrains-mono
        terminus_font
        font-awesome
        source-han-sans
        source-han-serif
        vista-fonts
        corefonts
        carlito
      ]
      ++ builtins.filter lib.isDerivation (builtins.attrValues pkgs.nerd-fonts);
    fontconfig = {
      enable = true;
      defaultFonts = {
        monospace = [
          "Hack Nerd Font"
          "Noto Sans Mono CJK JP"
        ];
        serif = [
          "Noto Serif"
          "Noto Serif CJK JP"
        ];
        sansSerif = [
          "Noto Sans"
          "Noto Sans CJK JP"
        ];
      };
    };
  };
}
