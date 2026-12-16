{
  inputs,
  pkgs,
  ...
}:
{
  environment.systemPackages = with inputs.nix-alien.packages.${pkgs.stdenv.hostPlatform.system}; [
    nix-alien
  ];
}
