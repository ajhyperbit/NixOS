# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A single-flake NixOS configuration for one user's Hyprland desktop. There is no application code or test suite; "building" means evaluating/building the NixOS system closure. The default branch is `nixos`.

## Commands

```bash
# Rebuild (wraps `nh os <action> -H <host>`; falls back to nixos-rebuild + nom)
./rebuild-flake.sh nixos switch     # actions: switch | boot | test | build | dry-activate
./rebuild-flake.sh check            # = nix flake check
./rebuild-flake.sh fmt              # = nix fmt

# Validate a change without root or activation (preferred for agents)
nix build .#nixosConfigurations.nixos.config.system.build.toplevel --dry-run
nix eval .#nixosConfigurations.nixos.config.<option.path>   # inspect a single option value

nix fmt            # treefmt: alejandra (prio 1) + nixfmt (prio 2), deadnix, shellcheck, shfmt, jsonfmt, yamlfmt
nix flake check    # runs the treefmt formatting check
nix build .#topology   # nix-topology diagram
```

Caveats for `rebuild-flake.sh`: it is interactive (prompts to update `flake.lock` via `scripts/update-flake.sh`, which runs `nix flake update` and **commits**), requires sudo, `pushd`s into `~/NixOS-Hyprland`, and on switch/boot creates a git tag `Gen-<hostname>-<gen>-<hash>[-dirty]`. Don't run it unattended.

Flakes only see git-tracked files — `git add` new `.nix` files before evaluating, or they will be "not found".

## Architecture

- **Only one host is wired into `flake.nix`: `nixosConfigurations.nixos`.** `hosts/nixos-otg/` is an in-progress portable host and is *not* referenced by the flake. The module list for the host is spelled out explicitly in `flake.nix`; a new host-specific file must be added there.
- **specialArgs** passed to every module: `inputs`, `self`, `system`, `username` (`ajhyperbit`), `host`, `home`, `cursor_size`, `cursor_theme`, `nix-cachyos-kernel`. Home Manager gets a subset via `extraSpecialArgs` in `hosts/nixos/nixos-hm.nix`, which imports only `hosts/<host>/home.nix` (most HM config is set inline from NixOS modules via `home-manager.users.${username}`).
- **Auto-imported directories** — any `.nix` file dropped into these is imported automatically (via `builtins.readDir`), no registration needed:
  - `hosts/common/common-cats/` (via `hosts/common/common-module.nix`) — core system config split by concern (boot, networking, services, nix-config, …).
  - `hosts/common/packages/pkg-cats/` (via `pkgs-module.nix`) — package categories. Each file declares `options.packages.<name>.enable` (default `true`) and gates its packages with `lib.mkIf`. Overlays under `pkg-cats/package-overlays/` are imported explicitly, not auto-imported (subdirectories are skipped).
- **Custom option namespaces**: `packages.*` (package categories), `nixos.ai.enable` (`hosts/nixos/ai.nix`, currently set `false` in `flake.nix`), `common.<file>.enable` for every `common-cats/` file, `local.hardware-clock` (`modules/local-hardware-clock.nix`), and `webhost.*` in `hosts/common/webhost/services/` (Forgejo, Grafana, Prometheus, cloudflared, ddns-updater; `default.nix` / `options.nix` / `config.nix` split) plus `webhost.forgejoRunner.*`. Option names match their file names (e.g. `pkg-cats/themes-fonts.nix` → `packages.themes-fonts.enable`).
- **`archive/`**: unused files moved out of the live tree, mirroring their original paths, each starting with a `# Archived from …` comment. Nothing there is imported or expected to evaluate; don't reference it from live modules.
- **Shared constants**: `hosts/common/variables.nix` is a plain attrset (git user, default browser/terminal, keyboard layout) consumed with `inherit (import ./variables.nix) …`, not a module.
- **Secrets**: sops-nix, `sops/config.nix` → `sops/secrets/secrets.yaml` (age-encrypted; recipients in `.sops.yaml`; key at `/etc/sops/age/keys.txt`). Never write plaintext secrets into Nix files; add them to the encrypted YAML with `sops` and reference via `config.sops.secrets.<name>.path`.
- **Inputs**: `nixpkgs` tracks `nixos-unstable`; `nixpkgs-stable` (`nixos-26.11`) is exposed through the `stable.nix` overlay for packages that break on unstable. Most inputs `follows` nixpkgs — keep that when adding inputs. Floorp comes from the user's own `floorp-flake` input (dropped from nixpkgs). Workarounds for upstream breakage go in `hosts/common/temp-fixes.nix`.
- **Kernel/CI**: CachyOS kernel (`hosts/nixos/cachyos-kernel.nix`). `.github/workflows/build-kernel.yml` builds the kernel and pushes to the `ajhyperbit` Cachix cache on pushes to `nixos` whose commit message starts with `chore: update flake.lock` — keep that exact message for lock updates.
- **Two CI hosts, one workflow dir**: the repo is pushed to both GitHub and the self-hosted Forgejo (`forgejo` remote). There is no `.forgejo/workflows/`, so Forgejo also picks up `.github/workflows/` and runs them on the local runner from `hosts/common/webhost/forgejo-runner.nix` (option `webhost.forgejoRunner.*`; labels `native` = host with Nix, `docker`/`ubuntu-latest` = podman containers). Heavy jobs (e.g. `build-kernel.yml`) must stay GitHub-only so they don't load the local machine: guard them with `github.server_url == 'https://github.com'` in the job's `if:`.

## AI usage disclosure (0rwx)

Unless otherwise stated, this repo declares **AI:W** under the [0rwx](https://0rwx.com) framework ("AI has read-write permissions" — AI collaboration; the human reads and fixes the code). The README carries the AI:W badge, a one-line disclosure blockquote and an "AI Usage" section; keep them if editing the README. Labels may be per commit rather than per file: the user may put a level in a commit message (AI:0 / AI:R / AI:W), which overrides the repo-wide AI:W for that commit's changes. Never add or alter an AI label on commits you didn't take part in. In PR descriptions you write, include a disclosure line (plain blockquote — avoid `[!NOTE]` alert/table syntax, it doesn't render outside GitHub):

```markdown
> **[AI:W](https://0rwx.com)** — Written with Claude Code; reviewed and verified by me.
```

`README.md` and `docs/ARCHITECTURE.md` have more detail (VFIO passthrough, sysctl hardening, AI stack).
