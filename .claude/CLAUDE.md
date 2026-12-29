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
- **specialArgs** passed to every module: `inputs`, `self`, `system`, `username` (`ajhyperbit`), `host`, `home`, `cursor_size`, `cursor_theme`, `nix-cachyos-kernel`. Home Manager gets a subset via `extraSpecialArgs` in `hosts/nixos/nixos-hm.nix`, which imports `hosts/common/home.nix` + `hosts/<host>/home.nix`.
- **Auto-imported directories** — any `.nix` file dropped into these is imported automatically (via `builtins.readDir`), no registration needed:
  - `hosts/common/common-cats/` (via `hosts/common/common-module.nix`) — core system config split by concern (boot, networking, services, nix-config, …).
  - `hosts/common/packages/pkg-cats/` (via `pkgs-module.nix`) — package categories. Each file declares `options.packages.<name>.enable` (default `true`) and gates its packages with `lib.mkIf`. Overlays under `pkg-cats/package-overlays/` are imported explicitly, not auto-imported (subdirectories are skipped).
- **Custom option namespaces**: `packages.*` (package categories), `nixos.ai.enable` (`hosts/nixos/ai.nix`, currently set `false` in `flake.nix`), driver modules in `modules/` (NVIDIA/AMD/Intel/VM guest), and the webhost modules in `hosts/common/webhost/{tailscale,nginx-reverse-proxy}/` which follow a `default.nix` / `options.nix` / `config.nix` split.
- **Shared constants**: `hosts/common/variables.nix` is a plain attrset (git user, default browser/terminal, keyboard layout) consumed with `inherit (import ./variables.nix) …`, not a module.
- **Secrets**: sops-nix, `sops/config.nix` → `sops/secrets/secrets.yaml` (age-encrypted; recipients in `.sops.yaml`; key at `/etc/sops/age/keys.txt`). Never write plaintext secrets into Nix files; add them to the encrypted YAML with `sops` and reference via `config.sops.secrets.<name>.path`.
- **Inputs**: `nixpkgs` tracks `nixos-unstable`; `nixpkgs-stable` (`nixos-26.11`) is exposed through the `stable.nix` overlay for packages that break on unstable. Most inputs `follows` nixpkgs — keep that when adding inputs. Floorp comes from the user's own `floorp-flake` input (dropped from nixpkgs). Workarounds for upstream breakage go in `hosts/common/temp-fixes.nix`.
- **Kernel/CI**: CachyOS kernel (`hosts/nixos/cachyos-kernel.nix`). `.github/workflows/build-kernel.yml` runs every 6 hours (and on manual dispatch): it runs `nix flake update nix-cachyos-kernel` in the runner's checkout without committing, and builds and pushes the kernel to the `ajhyperbit` Cachix cache only if Cachix doesn't already have that store path. This works because the input's `pinned` overlay builds against its own nixpkgs, so the kernel's store path depends only on the nix-cachyos-kernel revision.
- **Two CI hosts, one workflow dir each**: the repo lives on the self-hosted Forgejo (`forgejo` remote), which mirrors to GitHub. Only ever push to `forgejo`; GitHub gets the changes through the mirror. GitHub reads only `.github/workflows/`; Forgejo reads `.forgejo/workflows/` and, because that directory exists, ignores `.github/workflows/`. So put GitHub jobs in `.github/workflows/` and Forgejo jobs in `.forgejo/workflows/`. Don't symlink one directory to the other: both hosts read workflows from the git tree and are unlikely to follow a link. A job meant for both hosts needs a copy in each. Every workflow still guards its job with `github.server_url` in `if:` (`== 'https://github.com'` for GitHub jobs, `!=` for Forgejo jobs) as a safety net. Forgejo jobs run on the local runner from `hosts/common/webhost/forgejo-runner.nix` (option `webhost.forgejoRunner.*`; labels `native` = host with Nix, `docker`/`ubuntu-latest` = podman containers).
  - GitHub (`.github/workflows/`): heavy jobs such as `build-kernel.yml`, so they don't load the local machine.
  - Forgejo (`.forgejo/workflows/`): `check-flake-update.yml` (daily: build the system with the current `flake.lock`, `nix flake update`, build again; failures reported as a Forgejo issue labelled `flake-update` that says whether it was already broken before the update). It runs on `native` because it reuses the host's `/nix/store`, and it starts at 04:00 America/Chicago and is capped to finish within the runner's 3-hour job limit (well before 07:30). Its issue logic (failure kinds `eval`/`build`/`cache` as labels; only build-only issues auto-close) lives in `.forgejo/scripts/report-flake-update.sh`. Manual runs keep the inputs picked in the `keep` choice at their locked revision (default `nix-cachyos-kernel`; also `nixpkgs`, both, or nothing), use ~1/4 of the CPU threads and have no time limit; scheduled runs use ~3/4, and both builds share one `BUILD_MINUTES` deadline. Both builds go through `.forgejo/scripts/nix-build-capped.sh`. The CPU cap is `--max-jobs`/`--cores`, which the daemon honours from the runner's non-trusted user. Long `nix` commands in `native` jobs are wrapped in `setpriv --pdeathsig`: on cancel the runner kills only the step's shell, and without it the orphaned `nix` client keeps the daemon building.
  - In Forgejo workflows use the `FORGEJO_*` env vars (`FORGEJO_PATH`, `FORGEJO_OUTPUT`, `FORGEJO_TOKEN`, …). The runner unit's `PATH` holds only its `hostPackages`, so these jobs add `/run/current-system/sw/bin` to `FORGEJO_PATH`.

## AI usage disclosure (0rwx)

Unless otherwise stated, this repo declares **AI:W** under the [0rwx](https://0rwx.com) framework ("AI has read-write permissions" — AI collaboration; the human reads and fixes the code). The README carries the AI:W badge, a one-line disclosure blockquote and an "AI Usage" section; keep them if editing the README. Labels may be per commit rather than per file: the user may put a level in a commit message (AI:0 / AI:R / AI:W / AI:X, where AI:X means "AI made": the author can no longer read the work), which overrides the repo-wide AI:W for that commit's changes. Never add or alter an AI label on commits you didn't take part in. In PR descriptions you write, include a disclosure line (plain blockquote — avoid `[!NOTE]` alert/table syntax, it doesn't render outside GitHub):

```markdown
> **[AI:W](https://0rwx.com)** — Written with Claude Code; reviewed and verified by me.
```

`README.md` and `docs/ARCHITECTURE.md` have more detail (VFIO passthrough, sysctl hardening, AI stack), but parts are stale: e.g. `common.nix` is now `common-module.nix` + `common-cats/`, and the webhost dir now contains `tailscale` and `nginx-reverse-proxy` rather than Forgejo/Grafana/Cloudflare modules.
