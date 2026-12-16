{ pkgs, ... }: {
  # Enable IME
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = [ pkgs.fcitx5-mozc ];
  };

  # Japanese fonts for the IME (defaults are set in hosts/common/fonts.nix)
  fonts.packages = with pkgs; [
    noto-fonts-cjk-sans
    noto-fonts-cjk-serif
    ipafont
  ];
}
