# Shell history (atuin)
{
  lib,
  config,
  ...
}:
{
  options = {
    common.atuin.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = true;
      description = ''
        Atuin shell history with the up-arrow binding disabled.
      '';
    };
  };

  config = lib.mkIf config.common.atuin.enable {
    programs.atuin = {
      enable = true;
      flags = [
        "--disable-up-arrow"
      ];
      daemon.enable = false;
    };
    # environment.etc."atuin/config.toml".text = "";
  };
}
