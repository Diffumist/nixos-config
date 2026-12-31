{
  config,
  inputs,
  lib,
  ...
}:
let
  cfg = config.my.services.sing-box;
  blockedCidrs = [
    "0.0.0.0/8"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "::/128"
    "::1/128"
    "fe80::/10"
  ]
  ++ lib.optionals (!cfg.allowRanet) [
    "10.203.0.0/24"
    "fd42:203::/64"
  ];
  users = [
    {
      name = "default";
      password._secret = config.secretspec.secrets.singbox_passwd.path;
    }
  ];
in
{
  options.my.services.sing-box = {
    enable = lib.mkEnableOption "the shared sing-box proxy service";

    domain = lib.mkOption {
      type = lib.types.str;
      description = "Domain used for ACME certificate issuance.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 443;
      description = "Shared TCP and UDP listen port.";
    };

    allowSSH = lib.mkEnableOption "outbound SSH (port 22 and sniffed SSH protocol)";

    allowRanet = lib.mkEnableOption "outbound access to the ranet management mesh";
  };

  config = lib.mkIf cfg.enable {

    secretspec = {
      enable = true;
      secrets = {
        cloudflare_api_token = {
          description = "Cloudflare API token";
          providers = lib.mkDefault [ "sops-common" ];
          owner = "sing-box";
          group = "sing-box";
          restartUnits = [ "sing-box.service" ];
        };
        singbox_passwd = {
          description = "sing-box password";
          providers = [ "sops-host" ];
          owner = "sing-box";
          group = "sing-box";
          restartUnits = [ "sing-box.service" ];
        };
      };
    };

    services.sing-box = {
      enable = true;
      settings = {
        certificate_providers = [
          {
            type = "acme";
            tag = "acme";
            data_directory = "acme";
            default_server_name = cfg.domain;
            disable_http_challenge = true;
            disable_tls_alpn_challenge = true;
            dns01_challenge = {
              provider = "cloudflare";
              api_token._secret = config.secretspec.secrets.cloudflare_api_token.path;
            };
            domain = [ cfg.domain ];
            email = "services@diffumist.me";
            provider = "letsencrypt";
          }
        ];

        experimental.cache_file = {
          enabled = true;
          path = "cache.db";
        };

        dns = {
          servers = [
            {
              type = "tls";
              tag = "cloudflare-dns";
              server = "1.1.1.1";
              server_port = 853;
              tls = {
                enabled = true;
                server_name = "cloudflare-dns.com";
              };
            }
          ];
          final = "cloudflare-dns";
          strategy = "prefer_ipv4";
        };

        inbounds = [
          {
            listen = "::";
            listen_port = cfg.port;
            tag = "anytls-tcp-in";
            tls = {
              alpn = [
                "h2"
                "http/1.1"
              ];
              certificate_provider = "acme";
              enabled = true;
            };
            type = "anytls";
            inherit users;
          }
          {
            listen = "::";
            listen_port = cfg.port;
            masquerade = {
              rewrite_host = true;
              type = "proxy";
              url = "https://macguy.io";
            };
            tag = "hysteria-udp-in";
            tls = {
              alpn = [ "h3" ];
              certificate_provider = "acme";
              enabled = true;
            };
            type = "hysteria2";
            inherit users;
          }
        ];

        log = {
          level = "info";
          timestamp = true;
        };

        outbounds = [
          {
            tag = "direct";
            type = "direct";
          }
        ];

        route = {
          default_domain_resolver = {
            server = "cloudflare-dns";
            strategy = "prefer_ipv4";
          };
          final = "direct";
          rules = [
            {
              action = "sniff";
              inbound = [
                "anytls-tcp-in"
                "hysteria-udp-in"
              ];
              sniffer = [
                "http"
                "tls"
                "quic"
                "bittorrent"
              ]
              ++ lib.optional (!cfg.allowSSH) "ssh";
              timeout = "500ms";
            }
            {
              action = "reject";
              ip_cidr = blockedCidrs;
            }
            {
              action = "reject";
              protocol = [
                "bittorrent"
              ]
              ++ lib.optional (!cfg.allowSSH) "ssh";
            }
          ]
          ++ lib.optional (!cfg.allowSSH) {
            action = "reject";
            port = [ 22 ];
          };
        };
      };
    };

    my.systemd.harden = [ "sing-box" ];
    systemd.services.sing-box.confinement = {
      enable = true;
      # Upstream ExecStartPre script runs jq and chown from unit PATH inside the chroot.
      fullUnit = true;
    };

    systemd.services.sing-box.serviceConfig = {
      # Keep host user namespace so CAP_NET_BIND_SERVICE works on port 443.
      PrivateUsers = false;
      BindReadOnlyPaths = [
        config.secretspec.secrets.cloudflare_api_token.path
        config.secretspec.secrets.singbox_passwd.path
      ];
      # Clear upstream CAP_SYS_PTRACE/CAP_DAC_READ_SEARCH and keep only CAP_NET_BIND_SERVICE.
      AmbientCapabilities = [
        ""
        "CAP_NET_BIND_SERVICE"
      ];
      CapabilityBoundingSet = [
        ""
        "CAP_NET_BIND_SERVICE"
      ];
      # sing-box 1.14+ initializes a netlink socket on startup.
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
        "AF_NETLINK"
      ];
      # Confinement adds RuntimeDirectory=confinement/%n, turning $RUNTIME_DIRECTORY into a colon-separated list.
      ExecStart = lib.mkForce [
        ""
        "${lib.getExe config.services.sing-box.package} -D /var/lib/sing-box -C /run/sing-box run"
      ];
      ExecStartPre = lib.mkAfter [
        "${lib.getExe config.services.sing-box.package} -D /var/lib/sing-box -c /run/sing-box/config.json check"
      ];
    };

    networking.firewall = {
      allowedTCPPorts = [ cfg.port ];
      allowedUDPPorts = [ cfg.port ];
    };

    my.networking = {
      usedTCPPorts.sing-box = cfg.port;
      usedUDPPorts.sing-box = cfg.port;
    };
  };
}
