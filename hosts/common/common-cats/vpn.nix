# Japan WireGuard SOCKS5 proxy for DLsite
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.common.jpvpn;

  servers = [
    {
      name = "jp-free-29";
      publicKey = "NWZ7YE+USZz0HNbpi8DDUaJlN/zv2flMvTB48K7A5kE=";
      endpoint = "149.88.103.43:51820";
    }
    {
      name = "jp-free-30";
      publicKey = "80qDNuS6cbRa6m0nxDBaJxz4fU0VRaGWvIa5mGMZ1WI=";
      endpoint = "149.88.103.38:51820";
    }
    {
      name = "jp-free-31";
      publicKey = "A51GuD3kVrG+bw0ZYnmFvCpRDI6VktCHGRCTfLVf1jw=";
      endpoint = "149.88.103.33:51820";
    }
  ];

  mkConf =
    s:
    pkgs.writeText "${s.name}.conf" ''
      [Interface]
      PrivateKey = $WG_PRIVATE_KEY
      Address = 10.2.0.2/32
      DNS = 10.2.0.1

      [Peer]
      PublicKey = ${s.publicKey}
      Endpoint = ${s.endpoint}
      AllowedIPs = 0.0.0.0/0, ::/0

      [Socks5]
      BindAddress = 127.0.0.1:25344
    '';

  unitName = s: "wireproxy-${s.name}";

  jpvpn = pkgs.writeShellApplication {
    name = "jpvpn";
    runtimeInputs = [ pkgs.fzf ];
    text = ''
      case "''${1:-pick}" in
        off)    sudo systemctl stop 'wireproxy-*' ;;
        status) systemctl list-units 'wireproxy-*' ;;
        pick)
          choice=$(printf '%s\n' ${lib.escapeShellArgs (map (s: s.name) servers)} | fzf)
          sudo systemctl start "wireproxy-$choice"
          ;;
        *)      sudo systemctl start "wireproxy-$1" ;;
      esac
    '';
  };
in
{
  options = {
    common.jpvpn.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = true;
      description = ''
        On-demand ProtonVPN Japan tunnels exposed as a local SOCKS5 proxy,
        with a PAC file that routes only DLsite through it. Adds the
        jpvpn command for starting, switching, and stopping servers.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    sops.secrets."proton-wg-key" = { };
    sops.templates."wireproxy.env".content = ''
      WG_PRIVATE_KEY=${config.sops.placeholder."proton-wg-key"}
    '';

    environment.systemPackages = [ jpvpn ];

    # One unit per server; starting one stops the others
    systemd.services = lib.listToAttrs (
      map (
        s:
        lib.nameValuePair (unitName s) {
          description = "WireGuard SOCKS5 proxy (${s.name})";
          conflicts = map (o: "${unitName o}.service") (lib.filter (o: o.name != s.name) servers);
          serviceConfig = {
            ExecStart = "${pkgs.wireproxy}/bin/wireproxy -c ${mkConf s}";
            EnvironmentFile = config.sops.templates."wireproxy.env".path;
            DynamicUser = true;
            Restart = "on-failure";
            RestartSec = 2;
          };
        }
      ) servers
    );

    # Sends only DLsite through the proxy
    environment.etc."proxy.pac".text = ''
      function FindProxyForURL(url, host) {
        if (dnsDomainIs(host, ".dlsite.com") || host === "dlsite.com" ||
            dnsDomainIs(host, ".dlsite.jp") || host === "dlsite.jp")
          return "SOCKS5 127.0.0.1:25344";
        return "DIRECT";
      }
    '';
  };
}
