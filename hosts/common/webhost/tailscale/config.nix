{
  lib,
  pkgs,
  config,
  username,
  ...
}:
let
  domain = config.webhost.domain;
  grafanaPortStr = builtins.toString config.webhost.grafanaPort;
  searxngPortStr = builtins.toString config.webhost.searxngPort;
  forgejoPortStr = builtins.toString config.webhost.forgejoPort;
in
{
  imports = [
    ./options.nix
  ];

  config = lib.mkIf config.webhost.enable {
    services = {
      cloudflare-warp.enable = true;

      postgresql = {
        enable = true;
        ensureDatabases = [ "forgejo" ];
        ensureUsers = [
          {
            name = "forgejo";
            ensureDBOwnership = true;
          }
        ];
      };

      forgejo = {
        enable = true;
        database = {
          type = "postgres";
          user = "forgejo";
          name = "forgejo";
          socket = "/run/postgresql";
        };
        settings = {
          service.DISABLE_REGISTRATION = true;
          privacy.SHOW_USER_EMAIL = false;
          server = {
            DOMAIN = "git.${domain}";
            HTTP_PORT = config.webhost.forgejoPort;
            ROOT_URL = "https://git.${domain}/";
            SSH_PORT = config.webhost.domainSSH.port;
            SSH_DOMAIN = "ssh.${domain}";
          };
          actions = {
            ENABLED = true;
          };
        };
        lfs = {
          enable = true;
        };

        package = pkgs.stable.forgejo;
      };

      ddns-updater = {
        enable = config.webhost.enableDirectIPHosting.enable || config.webhost.domainSSH.enable;
        environment = lib.mkMerge [
          (lib.mkIf config.webhost.domainSSH.enable {
            CONFIG_FILEPATH = "/home/${username}/private/cloudflare/ddns-updater/config.json";
            DDNS_UPDATER_DATA_PATH = "/var/lib/ddns-updater";
          })
          (lib.mkIf (!config.webhost.domainSSH.enable) {
            CONFIG_FILEPATH = "/home/${username}/private/porkbun/ddns-updater/config.json";
            DDNS_UPDATER_DATA_PATH = "/var/lib/ddns-updater";
          })
        ];
      };

      nginx = {
        enable = true;
        virtualHosts."git.${domain}" = {
          onlySSL = true;
          useACMEHost = "git.${domain}";
          locations."/" = {
            proxyPass = "http://127.0.0.1:${forgejoPortStr}";
            proxyWebsockets = true;
            extraConfig = ''
              client_max_body_size 0;
              proxy_request_buffering off;
            '';
          };
        };
      };

      prometheus = {
        enable = true;
        globalConfig.scrape_interval = "5s";
        scrapeConfigs = [
          {
            job_name = "node";
            static_configs = [
              {
                targets = [ "localhost:${toString config.services.prometheus.exporters.node.port}" ];
              }
            ];
          }
        ];
        exporters.node = {
          enable = true;
          enabledCollectors = [
            "systemd"
            "pressure"
            "interrupts"
            "tcpstat"
          ];
        };
      };

      grafana = {
        enable = true;
        settings = {
          server = {
            http_addr = "127.0.0.1";
            http_port = config.webhost.grafanaPort;
            domain = "${domain}";
            root_url = "https://grafana.${domain}/";
          };
          security.secret_key = "$__file{${config.webhost.grafanaKey}}";
        };
      };

      # fail2ban = {
      #   enable = true;
      #   maxretry = 5;
      #   bantime = "1h";
      #   jails = {
      #     nginx-botsearch = ''
      #       enabled   = true
      #       port      = http,https
      #       filter    = nginx-botsearch
      #       logpath   = /var/log/nginx/access.log
      #       maxretry  = 5
      #     '';
      #   };
      # };

      cloudflared = {
        enable = true;
        tunnels = {
          "693f4fee-c3a1-4133-ad4c-872e1031858c" = {
            credentialsFile = "${config.webhost.cloudflareTunnelCert}";
            certificateFile = "${config.webhost.cloudflareOriginCertPK}";
            ingress = {
              "grafana.${domain}" = "http://localhost:${grafanaPortStr}";
              "search.${domain}" = "http://localhost:${searxngPortStr}";
              "git.${domain}" = "http://localhost:${forgejoPortStr}";
            };
            default = "http_status:404";
          };
        };
      };
    };

    #enable to debug cloudflared tunnel
    # systemd.services."cloudflared-tunnel-693f4fee-c3a1-4133-ad4c-872e1031858c" = {
    #   environment = {
    #     TUNNEL_LOGLEVEL = "debug";
    #   };
    # };

    security.acme = {
      acceptTerms = true;
      defaults.email = "${config.webhost.enableDirectIPHosting.email}";
      certs."git.${domain}" = {
        dnsProvider = "cloudflare";
        environmentFile = config.sops.secrets.cloudflareAcme.path;
        group = config.services.nginx.group;
        dnsResolver = "1.1.1.1:53";
      };
    };

    environment.systemPackages = with pkgs; [
      nginx
      forgejo
      cloudflared
    ];

    networking.hosts."127.0.0.1" = [ "git.ajhyperbit.dev" ];
  };
}
