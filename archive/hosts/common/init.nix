# Archived from NixOS-Hyprland/hosts/common/init.nix (not imported)
{
  pkgs,
  username,
  ...
}:
{
  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      substituters = [
        "https://cache.nixos.org?priority=10"
        "https://hyprland.cachix.org"
        "https://nix-community.cachix.org"
        "https://nix-gaming.cachix.org"
      ];

      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "nix-gaming.cachix.org-1:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4="
      ];
    };
  };

  environment = {
    systemPackages = with pkgs; [
      git
      nix-output-monitor
      networkmanager
    ];
    shellAliases = rec {
      rebuild = "/home/${username}/NixOS-Hyprland/rebuild-flake.sh";
    };
  };

  users.users."${username}" = {
    #initialHashedPassword = "$y$j9T$54o/3RK4qAaVQQIJhxrWQ1$9E3Fs.KWkEY03wrnoHvN7ZlQ4TwXzqv431lgkLGuYQ0";
  };

  networking.networkmanager.enable = true;

  programs = {
    nh = {
      enable = true;
      flake = "/home/${username}/NixOS-Hyprland";
    };
  };
}
