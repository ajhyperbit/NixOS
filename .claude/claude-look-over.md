Bugs fixed (each one checked with nix eval afterwards):
- lib.mkMerge = {…}: this was silently doing nothing. Your user is now actually in the ddclient group. The fontconfig defaults you intended (Hack Nerd Font plus Noto CJK JP) now apply; before, the default monospace font was a Nerd Fonts v2 name that no longer exists. I also added noto-fonts-cjk-serif so the new serif default actually resolves.
- Passwordless sudo: reboot, kexec and the two modprobe cec rules can now match. Two paths were missing a /, and the cec rules named sudo as the command.
- flatpak-repo service: it never ran before; it now runs at boot.
- pipewire-pulse low-latency settings: they're now written as flat dotted keys. Before, PipeWire ignored them.
- Smaller fixes:
  - The duplicate Home Manager import is gone.
  - The tag alias now points to scripts/tag.sh.
  - Only one hyprpolkitagent runs now (the Home Manager one).
  - The Ollama path now matches the SATA-SSD mount.
  - fonts.nix now binds lib properly.
- Scripts:
  - trim-generations.sh now reads the generation list correctly (before, every generation landed in a single array element), and its too-many-arguments check is fixed.
  - printf calls in that script and pin-gen.sh no longer print stray commas.
  - The rebuild-flake.sh usage text is fixed and its duplicated block removed.
- Repo hygiene: result-options is no longer tracked, .gitignore now ignores result*, and the CI comment is corrected.

Consistency changes:
- Archive: 27 unused files moved into archive/, mirroring their old paths, each with a # Archived from NixOS-Hyprland/… comment at the top. One heads-up: hosts/common/home.nix was never actually imported, so its cursor and qt6ct settings have never been applied. It's archived, not fixed.
- User account: now defined in one place, common-cats/user-config.nix, with no duplicate groups.
- Portals: all configured in xdg.nix, and the wlr portal is gone.
- Duplicates removed: packages listed twice, hostPlatform, the extra initrd modules, the /bin mount (envfs already provides it), and the hardcoded cursor sizes.
- Option names now match file names:
  - arduino (the file is renamed from ardunio.nix), themes-fonts, plasma, proton-ge.
  - New packages.heroic.enable and common.atuin.enable options.
  - common.xdg-qt is now common.xdg.
- Merged into other files: cachix-config.nix into nix-config.nix, and steam-override.nix into programs.steam.extraPackages.
- Webhost: webhost/tailscale/ is renamed to webhost/services/ (it holds Forgejo, Grafana and Cloudflare, not Tailscale). The duplicate sops import and the hardcoded hostname are gone, and two option descriptions are fixed.
- flake.nix: removed the unused nix4vscode and nix-vscode-extensions inputs, which also updated flake.lock, and cleaned up the garbled comments.
- Docs: CLAUDE.md, the README and ARCHITECTURE.md now match the repo. The AI:W sections are untouched.

Treefmt still has alejandra and nixfmt reformatting each other on every nix fmt run, as you chose. The final output is stable and the check passes.

Please test with ./rebuild-flake.sh nixos test:
- Screen sharing, since the wlr portal is gone.
- Audio.
- Fonts.
- sudo systemctl reboot without a password prompt.

For your awareness only, not changed:
- Strict rp_filter on an exit node: rp_filter=1 while the machine advertises a Tailscale exit node can drop forwarded traffic. Consider setting it to 2.
- Logging: WirePlumber debug logging is always on.
- Services you might not need: ClamAV, MariaDB, Plasma alongside Hyprland, and two notification daemons.
- DDNS secrets: the configs live in files outside sops.
- Firefox: enabled in programs.nix, then force-disabled in temp-fixes.nix.
- Overlapping packages: several browsers, office suites and fetch tools.
- Scripts: trim-generations.sh could be replaced by programs.nh.clean, tag.sh and rebuild-flake.sh duplicate the tagging logic, and --upgrade does nothing with flakes.
- devShell: it holds only Python and Lua.
- Hardcoded paths: /home/${username} is written out instead of using the home specialArg.
- Default kernel: zen is still the mkDefault kernel, which CachyOS overrides.
- nixos-otg: it has the same duplicate home.nix import, worth fixing when you wire that host in.