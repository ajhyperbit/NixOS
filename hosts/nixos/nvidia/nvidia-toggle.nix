{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.nixos.nvidia;

  nvidiaToggle = pkgs.writeShellApplication {
    name = "nvidia";
    runtimeInputs = with pkgs; [
      kmod
      psmisc
      util-linux
      coreutils
      gnused
      procps
      systemd
    ];
    text = ''
      GPU_IDS="${lib.concatStringsSep " " cfg.pciIds}"
    ''
    + builtins.readFile ./nvidia-toggle.sh;
  };
in
{
  options = {
    nixos.nvidia = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        example = true;
        description = ''
          Host-side NVIDIA driver for the passthrough GPU, plus the `nvidia`
          command (`nvidia --connect` / `nvidia --disconnect` / `nvidia --status`)
          that moves the card between vfio-pci and the host drivers at runtime.
          The card still boots bound to vfio-pci; the NVIDIA kernel modules are
          only loaded by `nvidia --connect`. When false, the host has no NVIDIA
          driver and the card stays with vfio-pci.
        '';
      };

      pciIds = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [
          "10de:2584" # RTX 3050 6GB (GA107)
          "10de:2291" # its HDMI audio function
        ];
        description = ''
          `vendor:device` IDs of every function of the passthrough GPU. Used for
          `vfio-pci.ids=` at boot (in virtualization.nix) whether or not
          `nixos.nvidia.enable` is set, and by the `nvidia` command to find the card.
        '';
      };

      hyprland.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Keep Hyprland (aquamarine) on the AMD card only, by pointing
          `AQ_DRM_DEVICES` at a udev symlink `/dev/dri/amd-primary`. Without this,
          a Hyprland session started while the NVIDIA card is connected may open
          it as a second GPU and block `nvidia --disconnect`.
          If the symlink is ever missing, Hyprland will fail to start.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # Keeps the default drivers and turns on nixpkgs' hardware.nvidia module.
        # services.xserver.enable is false, so nothing NVIDIA is loaded at boot.
        services.xserver.videoDrivers = [
          "modesetting"
          "fbdev"
          "nvidia"
        ];

        hardware.nvidia = {
          # The open module loads nvidia_uvm eagerly at boot, before the card
          # is bound to the host, so use the proprietary one.
          open = false;
          # Both touch the card even when vfio-pci owns it.
          powerManagement.enable = false;
          nvidiaPersistenced = false;
        };

        environment.systemPackages = [ nvidiaToggle ];
      }

      (lib.mkIf cfg.hyprland.enable {
        services.udev.extraRules = ''
          SUBSYSTEM=="drm", KERNEL=="card[0-9]*", DRIVERS=="amdgpu", SYMLINK+="dri/amd-primary"
        '';
        environment.sessionVariables.AQ_DRM_DEVICES = "/dev/dri/amd-primary";
      })
    ]
  );
}
