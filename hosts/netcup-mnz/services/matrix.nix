{ config, ... }:
let
  domain = "mux.im";
  livekitDomain = "rtc.mux.im";
  livekitApiKey = "tuwunel";
  port = 6167;
  livekitPort = 7880;
  livekitTcpPort = 7881;
  livekitUdpPortStart = 50000;
  livekitUdpPortEnd = 51000;
in
{
  secretspec = {
    enable = true;
    secrets = {
      tuwunel_registration_token = {
        description = "Tuwunel Matrix registration token";
        providers = [ "sops-host" ];
        owner = config.services.matrix-tuwunel.user;
        restartUnits = [ "tuwunel.service" ];
      };
      tuwunel_oidc_secret = {
        description = "Tuwunel Matrix OIDC client secret";
        providers = [ "sops-host" ];
        owner = config.services.matrix-tuwunel.user;
        restartUnits = [ "tuwunel.service" ];
      };
      tuwunel_livekit_api_secret = {
        description = "Shared LiveKit API secret for Tuwunel and LiveKit";
        providers = [ "sops-host" ];
      };
    };

    templates = {
      "tuwunel-livekit.env" = {
        owner = "root";
        group = "root";
        mode = "0400";
        restartUnits = [ "tuwunel.service" ];
        content = ''
          TUWUNEL_LIVEKIT__API_SECRET=${config.secretspec.placeholder.tuwunel_livekit_api_secret}
        '';
      };
      "livekit.keys" = {
        owner = "root";
        group = "root";
        mode = "0400";
        restartUnits = [ "livekit.service" ];
        content = ''
          ${livekitApiKey}: ${config.secretspec.placeholder.tuwunel_livekit_api_secret}
        '';
      };
    };
  };

  services.matrix-tuwunel = {
    enable = true;
    environmentFile = config.secretspec.templates."tuwunel-livekit.env".path;
    settings.global = {
      server_name = domain;
      port = [ port ];
      allow_registration = false;
      rocksdb.allow_fallocate = false;
      typing.allow_outgoing = false;
      registration_token_file = config.secretspec.secrets.tuwunel_registration_token.path;
      well_known.client = "https://${domain}";
      media.url_preview = {
        domain_explicit_allowlist = [ "*" ];
      };
      livekit = {
        url = "wss://${livekitDomain}";
        api_key = livekitApiKey;
      };
      identity_provider = [
        {
          brand = "PocketID";
          client_id = "0f44bde0-a99b-4e16-b1a9-876f8c55196c";
          client_secret_file = config.secretspec.secrets.tuwunel_oidc_secret.path;
          unique_id_fallbacks = false;
          trusted = true;
          issuer_url = "https://id.418.cat";
          callback_url = "https://mux.im/_matrix/client/unstable/login/sso/callback/0f44bde0-a99b-4e16-b1a9-876f8c55196c";
        }
      ];
    };
  };

  services.livekit = {
    enable = true;
    keyFile = config.secretspec.templates."livekit.keys".path;
    openFirewall = false;
    settings = {
      port = livekitPort;
      rtc = {
        tcp_port = livekitTcpPort;
        port_range_start = livekitUdpPortStart;
        port_range_end = livekitUdpPortEnd;
        use_external_ip = false;
        ips.excludes = [
          "10.0.0.0/8"
          "172.16.0.0/12"
          "192.168.0.0/16"
          "100.64.0.0/10"
          "fd00::/8"
          "fe80::/10"
        ];
      };
      webhook = {
        api_key = livekitApiKey;
        urls = [ "http://127.0.0.1:${toString port}/_tuwunel/livekit/webhook" ];
      };
    };
  };

  networking.firewall = {
    allowedTCPPorts = [ livekitTcpPort ];
    allowedUDPPortRanges = [
      {
        from = livekitUdpPortStart;
        to = livekitUdpPortEnd;
      }
    ];
  };

  my.systemd.harden = [
    "livekit"
    "tuwunel"
  ];
  systemd.services.tuwunel = {
    confinement = {
      enable = true;
      # TUWUNEL_CONFIG is passed via Environment rather than ExecStart.
      fullUnit = true;
    };
    serviceConfig.BindReadOnlyPaths = [
      config.secretspec.secrets.tuwunel_registration_token.path
      config.secretspec.secrets.tuwunel_oidc_secret.path
    ];
  };

  my.services.caddy = {
    enable = true;
    virtualHosts = {
      ${domain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
        reaction = {
          enable = true;
          name = "matrix-caddy";
          methods = [ "POST" ];
          uriRegex = "/_matrix/client/[^\"?]+/login";
          statuses = [
            401
            403
          ];
          retry = 5;
        };
      };
      ${livekitDomain} = {
        useCloudflareACME = true;
        enableCompression = false;
      };
    };
  };
  services.caddy.virtualHosts = {
    ${domain}.extraConfig = ''
      # Delegation lets federation and clients use 443 instead of 8448.
      handle /.well-known/matrix/server {
        header Content-Type application/json
        respond `{"m.server":"${domain}:443"}`
      }

      handle /.well-known/matrix/client {
        header Content-Type application/json
        header Access-Control-Allow-Origin "*"
        respond `{"m.homeserver":{"base_url":"https://${domain}"}}`
      }

      handle /.well-known/matrix/support {
        header Content-Type application/json
        header Access-Control-Allow-Origin "*"
        respond `{"contacts":[{"email_address":"i@${domain}","matrix_id":"@diffumist:${domain}","role":"m.role.admin"}]}`
      }

      handle /.well-known/openid-configuration {
        reverse_proxy 127.0.0.1:${toString port}
      }

      handle /_matrix/* {
        reverse_proxy 127.0.0.1:${toString port}
      }

      handle /_tuwunel/oidc/* {
        reverse_proxy 127.0.0.1:${toString port}
      }

      handle /_tuwunel/sso/* {
        reverse_proxy 127.0.0.1:${toString port}
      }

      handle {
        respond 404
      }
    '';
    ${livekitDomain}.extraConfig = ''
      reverse_proxy 127.0.0.1:${toString livekitPort}
    '';
  };

  my.networking.usedTCPPorts = {
    tuwunel = port;
    livekit-http = livekitPort;
    livekit-rtc = livekitTcpPort;
  };
}
