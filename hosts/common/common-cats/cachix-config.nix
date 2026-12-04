{ ... }: {
  nix.settings = {
    extra-substituters = [ "https://ajhyperbit.cachix.org" ];
    extra-trusted-public-keys = [
      "ajhyperbit.cachix.org-1:KG8xTmDqpeYnkvy26WaG7ThrYYkFMly9iuAtiVYGAFE="
    ];
  };
}
