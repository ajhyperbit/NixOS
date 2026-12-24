{ pkgs, ... }: {
  fonts = {
    enableDefaultPackages = true;

    packages = with pkgs; [
      noto-fonts
      source-han-sans
      source-han-serif
      font-awesome
      fira-code
      inter
      corefonts
      vista-fonts

      nerd-fonts.jetbrains-mono
      nerd-fonts.profont # OBS text sources
      nerd-fonts.symbols-only
    ];

    fontconfig = {
      enable = true;
      defaultFonts = {
        monospace = [ "JetBrainsMono Nerd Font Mono" ];
        serif = [
          "Noto Serif"
          "Source Han Serif"
        ];
        sansSerif = [
          "Noto Sans"
          "Source Han Sans"
        ];
      };
    };
  };
}
