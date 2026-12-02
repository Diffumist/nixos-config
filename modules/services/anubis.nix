{ config, lib, ... }:
let
  cfg = config.my.services.anubis;
in
{
  options.my.services.anubis = lib.mkOption {
    default = { };
    description = "Anubis anti-scraper proxies listening on loopback, fronted by Caddy.";
    type = lib.types.attrsOf (
      lib.types.submodule (
        { config, ... }:
        {
          options = {
            port = lib.mkOption {
              type = lib.types.port;
              description = "Loopback port Anubis listens on.";
            };
            target = lib.mkOption {
              type = lib.types.str;
              example = "http://127.0.0.1:3000";
              description = "Upstream that passing requests are forwarded to.";
            };
            caddyProxy = lib.mkOption {
              type = lib.types.lines;
              readOnly = true;
              description = "Caddy reverse_proxy directive that sends traffic through this instance.";
              default = ''
                reverse_proxy 127.0.0.1:${toString config.port} {
                  header_up X-Real-IP {client_ip}
                  header_up X-Http-Version {http.request.proto}
                  header_up X-TLS-SNI-Name {http.request.tls.server_name}
                }
              '';
            };
          };
        }
      )
    );
  };

  config = lib.mkIf (cfg != { }) {
    services.anubis.instances = lib.mapAttrs (_: instance: {
      enable = true;
      settings = {
        BIND_NETWORK = "tcp";
        BIND = "127.0.0.1:${toString instance.port}";
        TARGET = instance.target;
      };
    }) cfg;

    my.systemd.harden = map (name: "anubis-${name}") (lib.attrNames cfg);

    my.networking.usedTCPPorts = lib.mapAttrs' (
      name: instance: lib.nameValuePair "anubis-${name}" instance.port
    ) cfg;
  };
}
