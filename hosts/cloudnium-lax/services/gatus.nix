{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  domain = "status.diffumist.dev";
  port = 8080;
  certificateWarningThreshold = "336h";
  ranetNodes = config.my.services.ranet.nodes;
  mkHttpEndpoint =
    {
      name,
      group,
      url,
      statusConditions ? [ "[STATUS] == 200" ],
      responseTimeLimit ? 5000,
      ignoreRedirect ? false,
    }:
    {
      inherit name group url;
      interval = "1m";
      ui = {
        hide-url = true;
        hide-hostname = true;
        hide-errors = true;
      };
      conditions =
        statusConditions
        ++ [
          "[RESPONSE_TIME] < ${toString responseTimeLimit}"
        ]
        ++ lib.optionals (lib.hasPrefix "https://" url) [
          "[CERTIFICATE_EXPIRATION] > ${certificateWarningThreshold}"
        ];
      alerts = [ { type = "ntfy"; } ];
    }
    // lib.optionalAttrs ignoreRedirect {
      client.ignore-redirect = true;
    };
in
{
  secretspec = {
    enable = true;
    providers.sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
    secrets."ntfy/in_pub_token" = {
      description = "ntfy write-only access token for in-* topics";
      providers = [ "sops-ntfy" ];
    };
    templates."gatus.env" = {
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = [ "gatus.service" ];
      content = ''
        NTFY_IN_PUB_TOKEN=${config.secretspec.placeholder."ntfy/in_pub_token"}
      '';
    };
  };

  services.gatus = {
    enable = true;
    environmentFile = config.secretspec.templates."gatus.env".path;
    settings = {
      alerting.ntfy = {
        url = "https://ntfy.diffumist.me";
        topic = "in-svc";
        token = "\${NTFY_IN_PUB_TOKEN}";
        priority = 4;
        click = "https://${domain}";
        default-alert = {
          enabled = true;
          failure-threshold = 5;
          success-threshold = 5;
          send-on-resolved = true;
        };
      };
      web = {
        address = "127.0.0.1";
        inherit port;
      };
      ui = {
        title = "Diffumist's Service Status";
        header = "Diffumist's Service Status";
        dashboard-heading = "Service Health";
        dashboard-subheading = "Live availability and response time";
        default-sort-by = "group";
      };
      storage = {
        type = "postgres";
        path = "postgresql:///gatus?host=/run/postgresql&user=gatus&sslmode=disable";
        maximum-number-of-results = 1440;
        maximum-number-of-events = 100;
      };
      metrics = true;
      endpoints = map mkHttpEndpoint [
        {
          name = "Komari";
          group = "Monitoring";
          url = "https://sla.qzz.io";
        }
        {
          name = "Grafana";
          group = "Monitoring";
          url = "https://grafana.diffumist.dev/api/health";
        }
        {
          name = "Loki";
          group = "Monitoring";
          url = "https://logs.diffumist.dev/ready";
        }
        {
          name = "VictoriaMetrics";
          group = "Monitoring";
          url = "https://metrics.diffumist.dev/health";
        }
        {
          name = "Pocket ID";
          group = "Identity";
          url = "https://id.418.cat/healthz";
          statusConditions = [ "[STATUS] == 204" ];
        }
        {
          name = "OAuth";
          group = "Identity";
          url = "https://oauth.diffumist.me/ready";
        }
        {
          name = "Vaultwarden";
          group = "Identity";
          url = "https://vault.diffumist.me/alive";
        }
        {
          name = "Matrix";
          group = "Applications";
          url = "https://mux.im/_matrix/client/versions";
        }
        {
          name = "Mail";
          group = "Applications";
          url = "https://mail.mux.im/robots.txt";
        }
        {
          name = "CLI Proxy API";
          group = "Applications";
          url = "https://ai.503418.xyz/v1/models";
          statusConditions = [ "[STATUS] == 401" ];
        }
        {
          name = "SearXNG";
          group = "Applications";
          url = "https://search.503418.xyz/healthz";
          statusConditions = [
            "[STATUS] == 200"
            "[BODY] == OK"
          ];
        }
        {
          name = "SillyTavern";
          group = "Applications";
          url = "https://tavern.diffumist.me";
          statusConditions = [ "[STATUS] == 302" ];
          ignoreRedirect = true;
        }
        {
          name = "Pastebin";
          group = "Applications";
          url = "https://nixos.bond";
        }
        {
          name = "418.cat";
          group = "Applications";
          url = "https://418.cat";
        }
        {
          name = "Transmission";
          group = "Media";
          url = "https://bt.503418.xyz/transmission/rpc";
          statusConditions = [ "[STATUS] == 401" ];
        }
        {
          name = "PowerDNS API";
          group = "DN42";
          url = "https://zones.diffumist.me/";
        }
        {
          name = "Dufs (Tokyo)";
          group = "Infrastructure";
          url = "https://file.diffumist.io/__dufs__/health";
        }
        {
          name = "Dufs (Hong Kong)";
          group = "Infrastructure";
          url = "https://file.503418.xyz/__dufs__/health";
        }
        {
          name = "Attic";
          group = "Infrastructure";
          url = "https://attic.diffumist.me";
        }
        {
          name = "Forgejo";
          group = "Infrastructure";
          url = "https://git.418.cat/api/healthz";
        }
        {
          name = "Garage UI";
          group = "Infrastructure";
          url = "https://s3-ui.418.cat/health";
        }
        {
          name = "Garage S3";
          group = "Infrastructure";
          url = "https://s3.418.cat";
          statusConditions = [ "[STATUS] == 403" ];
        }
        {
          name = "Headscale";
          group = "Infrastructure";
          url = "https://scale.503418.xyz/health";
        }
        {
          name = "Bark";
          group = "Notifications";
          url = "https://bark.diffumist.me/healthz";
        }
        {
          name = "ntfy";
          group = "Notifications";
          url = "https://ntfy.diffumist.me/v1/health";
        }
        {
          name = "Immich";
          group = "Media";
          url = "https://immich.diffumist.me/api/server/ping";
        }
        {
          name = "LMS";
          group = "Media";
          url = "https://lms.diffumist.io/";
        }
        {
          name = "OpenList";
          group = "Media";
          url = "http://${ranetNodes.liteserver-ams.ipv4}:5244/ping";
          statusConditions = [
            "[STATUS] == 200"
            "[BODY] == pong"
          ];
        }
        {
          name = "Kikoto";
          group = "Media";
          url = "https://kikoto.503418.xyz/";
        }
        {
          name = "Flap Damping";
          group = "DN42";
          url = "https://flap-dn42.diffumist.me";
        }
        {
          name = "Autopeer";
          group = "DN42";
          url = "https://peering.diffumist.me";
        }
      ];
    };
  };

  # Probe endpoints with broad 401/403 reaction rules over ranet, and local Loki over loopback.
  networking.hosts = {
    "127.0.0.1" = [ "logs.diffumist.dev" ];
    "::1" = [ "logs.diffumist.dev" ];
    ${ranetNodes.hostdzire-sfo.ipv4} = [ "search.503418.xyz" ];
    ${ranetNodes.hostdzire-sfo.ipv6} = [ "search.503418.xyz" ];
    ${ranetNodes.netcup-mnz.ipv4} = [ "attic.diffumist.me" ];
    ${ranetNodes.netcup-mnz.ipv6} = [ "attic.diffumist.me" ];
    ${ranetNodes.netcup-nue.ipv4} = [ "ntfy.diffumist.me" ];
    ${ranetNodes.netcup-nue.ipv6} = [ "ntfy.diffumist.me" ];
    ${ranetNodes.noboard-tyo.ipv4} = [ "file.diffumist.io" ];
    ${ranetNodes.noboard-tyo.ipv6} = [ "file.diffumist.io" ];
    ${ranetNodes.vpstown-hkg.ipv4} = [ "file.503418.xyz" ];
    ${ranetNodes.vpstown-hkg.ipv6} = [ "file.503418.xyz" ];
  };

  my.services.postgresql.ensureLocalDatabases = [ "gatus" ];

  systemd.services.gatus = helpers.systemd.mkService {
    after = [
      "postgresql.service"
      "postgresql-setup.service"
    ];
    requires = [
      "postgresql.service"
      "postgresql-setup.service"
    ];
  };

  # Trust Cloudflare Origin CA ECC root so ranet-direct probes of proxied hosts verify TLS.
  security.pki.certificateFiles = [
    (pkgs.fetchurl {
      url = "https://developers.cloudflare.com/ssl/static/origin_ca_ecc_root.pem";
      hash = "sha256-ylbFspkY+veQRrHBcmw113FZUaNURbLmP1bqWnC3r5w=";
    })
  ];

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';

  services.vmagent.prometheusConfig.scrape_configs = [
    {
      job_name = "integrations/gatus";
      static_configs = [
        {
          targets = [ "127.0.0.1:${toString port}" ];
          labels.instance = config.networking.hostName;
        }
      ];
    }
  ];

  my.networking.usedTCPPorts.gatus = port;
}
