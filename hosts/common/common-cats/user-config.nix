# User configuration
{
  lib,
  config,
  username,
  ...
}:
let
  inherit (import ../variables.nix) gitUsername;
in
{
  options = {
    common.user-config.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = true;
      description = ''
        Primary user configuration, creating the normal user and
        assigning supplementary groups for flatpak, disk, sshd,
        networkmanager, wheel, audio, video, greeter, gamemode, seat,
        dialout, and ydotool access.
      '';
    };
  };

  config = lib.mkIf config.common.user-config.enable {
    users.users.${username} = {
      isNormalUser = true;
      homeMode = "755";
      description = gitUsername;
      extraGroups = [
        "flatpak"
        "disk"
        "sshd"
        "networkmanager"
        "wheel"
        "audio"
        "video"
        "input"
        "scanner"
        "lp"
        "greeter"
        "gamemode"
        "seat"
        "dialout"
        "ydotool"
      ];
    };
  };
}
