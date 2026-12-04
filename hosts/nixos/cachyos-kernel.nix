{
  pkgs,
  nix-cachyos-kernel,
  ...
}:
{
  nixpkgs.overlays = [ nix-cachyos-kernel.overlays.pinned ]; # Force usage of binary cache if possible.

  boot.kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest;
}
