# Archived from NixOS-Hyprland/hosts/common/dotfiles/git.nix (not imported)
{ username, ... }:
let
  inherit (import ./variables.nix) gitEmail;
in
{
  programs.git = {
    enable = true;
    config = {
      init = {
        defaultBranch = "main";
      };
      user = {
        name = "${username})";
        email = "${gitEmail}";
      };
      commit.gpgsign = "true";
    };
  };
}
