{
  lib,
  pkgs,
  config,
  ...
}:
{
  boot.kernelParams = [
    "amd_iommu=on"
    "iommu=pt"
    # Blindfold the host from touching the RTX 3050 (IDs from nvidia/nvidia-toggle.nix);
    # `nvidia --connect` hands it to the host at runtime when nixos.nvidia.enable is set.
    "vfio-pci.ids=${lib.concatStringsSep "," config.nixos.nvidia.pciIds}"

    "kvmfr.static_size_mb=128"
  ];

  boot.extraModulePackages = [ config.boot.kernelPackages.kvmfr ];

  boot.initrd.kernelModules = [
    "vfio"
    "vfio_pci"
    "vfio_iommu_type1"
    "kvm-amd"
  ];

  boot.kernelModules = [
    "kvmfr"
  ];

  services.udev.extraRules = ''
    # Enable runtime power management for the RTX 3050
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{device}=="0x2584", ATTR{power/control}="auto"
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{device}=="0x2291", ATTR{power/control}="auto"

    # 4. Correct modern permissions rules for the KVMFR character device
    SUBSYSTEM=="kvmfr", GROUP="kvm", MODE="0660", TAG+="uaccess"
  '';

  virtualisation.libvirtd.qemu.verbatimConfig = ''
    namespaces = []
    cgroup_device_acl = [
      "/dev/null", "/dev/full", "/dev/zero",
      "/dev/random", "/dev/urandom",
      "/dev/ptmx", "/dev/kvm", "/dev/vfio/vfio",
      "/dev/kvmfr0"
    ]
  '';

  environment.systemPackages = with pkgs; [
    looking-glass-client
  ];

  environment.etc."looking-glass-client.ini".text = ''
    [app]
    shmFile=/dev/kvmfr0
  '';
}
