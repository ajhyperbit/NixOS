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

  # The command plus its zsh and bash completions (linked via share/zsh and
  # share/bash-completion in environment.pathsToLink).
  nvidiaPackage = pkgs.symlinkJoin {
    name = "nvidia";
    paths = [
      nvidiaToggle
      (pkgs.writeTextDir "share/zsh/site-functions/_nvidia" (builtins.readFile ./completions/_nvidia))
      (pkgs.writeTextDir "share/bash-completion/completions/nvidia" (
        builtins.readFile ./completions/nvidia.bash
      ))
    ];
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
          Keep Hyprland (aquamarine) off the NVIDIA card, so it never holds the
          card open and blocks `nvidia --disconnect`.

          aquamarine opens every DRM card that appears while it runs, ignoring
          `AQ_DRM_DEVICES` (that is only read at startup), and opens it through
          logind's TakeDevice. logind only hands out devices it has attached to
          the session's seat, which needs udev's `seat` tag. This removes the
          `seat` and `master-of-seat` tags from the NVIDIA card's DRM node, so
          TakeDevice fails and the compositor (any logind-based one) skips the
          card, both on hotplug and at startup. Render nodes are untouched, so
          CUDA, NVENC and PRIME offload still work; only driving displays
          plugged into the NVIDIA card from the compositor is lost.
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

        environment.systemPackages = [ nvidiaPackage ];
      }

      (lib.mkIf cfg.hyprland.enable {
        # extraRules lands in 99-local.rules, after 71-seat.rules adds the tags.
        services.udev.extraRules = ''
          SUBSYSTEM=="drm", KERNEL=="card[0-9]*", DRIVERS=="nvidia", TAG-="seat", TAG-="master-of-seat"
        '';
      })
    ]
  );
}
