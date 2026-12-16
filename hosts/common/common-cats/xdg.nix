# XDG portal and Qt configuration
{
  lib,
  pkgs,
  config,
  ...
}:
{
  options = {
    common.xdg.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = true;
      description = ''
        XDG desktop portal configuration, enabling xdg-open to use the
        portal, the SPICE vdagentd service, and Qt theming.
      '';
    };
  };

  config = lib.mkIf config.common.xdg.enable {
    services.spice-vdagentd.enable = true;

    xdg = {
      # The Hyprland portal comes from programs.hyprland and the KDE one from
      # Plasma; the wlr portal is intentionally not enabled (it conflicts with
      # xdg-desktop-portal-hyprland for screen sharing).
      portal = {
        enable = true;
        extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
        xdgOpenUsePortal = true;
        configPackages = [
          pkgs.xdg-desktop-portal-gtk
          pkgs.xdg-desktop-portal
        ];
      };
    };
    qt = {
      enable = true;
      #style = "breeze";
    };
  };
}
