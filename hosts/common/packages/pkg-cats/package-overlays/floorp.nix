{
  pkgs,
  inputs,
  ...
}:
{
  environment.systemPackages = [ inputs.floorp.packages.${pkgs.stdenv.hostPlatform.system}.default ];
}
