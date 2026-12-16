{
  lib,
  pkgs,
  config,
  ...
}:
let
  cfg = config.webhost.forgejoRunner;
  instance = config.services.forgejo-runner.instances.forgejo;
  unit = "forgejo-runner-forgejo";

  # forgejo-runner supports `token_url` but has no `uuid_url`, so the UUID would otherwise have to
  # be inlined into the world-readable config in the Nix store. Instead the store config carries a
  # placeholder that is replaced at service start with the UUID decrypted by sops.
  uuidPlaceholder = "@FORGEJO_RUNNER_UUID@";
  startScript = pkgs.writeShellScript "${unit}-start" ''
    set -euo pipefail
    uuid=$(${pkgs.coreutils}/bin/tr -d '[:space:]' < "$CREDENTIALS_DIRECTORY/runner_uuid")
    ${pkgs.gnused}/bin/sed "s|${uuidPlaceholder}|$uuid|" ${instance.configFile} > "$RUNTIME_DIRECTORY/config.yaml"
    exec ${lib.getExe config.services.forgejo-runner.package} daemon --config "$RUNTIME_DIRECTORY/config.yaml"
  '';
in
{
  options.webhost.forgejoRunner = {
    enable = lib.mkEnableOption ''
      a Forgejo Actions runner connected to the local Forgejo instance.
      Create the runner in Forgejo (Site Administration -> Actions -> Runners -> Create new runner)
      and add its UUID and token to sops/secrets/secrets.yaml as `forgejoRunnerUUID` and
      `forgejoRunnerToken`
    '';

    capacity = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1;
      description = "Maximum number of jobs the runner executes concurrently.";
    };
  };

  config = lib.mkIf (config.webhost.enable && cfg.enable) {
    sops.secrets = {
      forgejoRunnerToken.restartUnits = [ "${unit}.service" ];
      forgejoRunnerUUID.restartUnits = [ "${unit}.service" ];
    };

    services.forgejo-runner.instances.forgejo = {
      enable = true;
      settings = {
        runner = {
          capacity = cfg.capacity;
          labels = [
            # Runs directly on the host with Nix available (`runs-on: native`).
            "native:host"
            # Container jobs via podman's docker-compatible socket.
            "docker:docker://node:20-bookworm"
            "ubuntu-latest:docker://node:20-bookworm"
          ];
        };
        # Containers need to reach Forgejo on the host loopback.
        container.network = "host";
        server.connections.default = {
          # Talk to Forgejo directly instead of going out through Cloudflare.
          url = "http://127.0.0.1:${toString config.webhost.forgejoPort}/";
          uuid = uuidPlaceholder;
        };
      };
      secrets.server.connections.default.token_url = config.sops.secrets.forgejoRunnerToken.path;
      hostPackages = with pkgs; [
        bash
        coreutils
        curl
        gawk
        gnused
        nodejs
        wget
        nix
      ];
    };

    systemd.services.${unit}.serviceConfig = {
      LoadCredential = [ "runner_uuid:${config.sops.secrets.forgejoRunnerUUID.path}" ];
      RuntimeDirectory = unit;
      RuntimeDirectoryMode = "0700";
      ExecStart = lib.mkForce startScript;
    };
  };
}
