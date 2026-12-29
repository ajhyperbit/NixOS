# Nix and nixpkgs configuration
{
  lib,
  config,
  ...
}:
{
  options = {
    common.nix-config.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = true;
      description = ''
        Nix and nixpkgs configuration, including experimental flake
        features, automatic store optimisation, binary cache
        substituters and trusted public keys, and unfree package
        allowance.
      '';
    };
  };

  config = lib.mkIf config.common.nix-config.enable {
    nix = {
      optimise = {
        automatic = true;
        dates = [ "06:00" ];
      };
      settings = {
        #warn-dirty = false;
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        #auto-optimise-store = true;
        substituters = [
          "https://cache.nixos.org?priority=10"
          "https://nix-community.cachix.org"
          "https://nix-gaming.cachix.org"
          # CUDA: NixOS CUDA team's cache, and Flox's (licensed by NVIDIA to
          # redistribute CUDA; builds nixpkgs, so store paths match)
          "https://cache.nixos-cuda.org"
          "https://cache.flox.dev"
        ];

        trusted-public-keys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          "nix-gaming.cachix.org-1:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4="
          "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
          "flox-cache-public-1:7F4OyH7ZCnFhcze3fJdfyXYLQw/aV7GEed86nQ7IsOs="
        ];
      };
      #gc = {
      #  automatic = true;
      #  dates = "weekly";
      #  options = "--delete-older-than 60d";
      #};
    };

    nixpkgs = {
      config = {
        allowUnfree = true;
      };
    };
  };
}
