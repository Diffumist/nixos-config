{
  config,
  inputs,
  ...
}:
let
  grafanaDomain = "grafana.diffumist.dev";
  metricsDomain = "metrics.diffumist.dev";
  grafanaPort = 3000;
  victoriametricsPort = 8428;
in
{
  secretspec = {
    enable = true;
    providers.sops-grafana = "sops:../nixos-secrets/hosts/hostdzire-sfo/services/grafana.yaml";
    secrets = {
      "grafana/admin_password" = {
        description = "Grafana admin password";
        providers = [ "sops-grafana" ];
        owner = "grafana";
        group = "grafana";
        restartUnits = [ "grafana.service" ];
      };
      "grafana/secret_key" = {
        description = "Grafana secret key";
        providers = [ "sops-grafana" ];
        owner = "grafana";
        group = "grafana";
        restartUnits = [ "grafana.service" ];
      };
      "victoriametrics/write_passwd_hash" = {
        description = "VictoriaMetrics write basic auth password hash";
        providers = [ "sops-grafana" ];
        owner = "caddy";
        group = "caddy";
      };
    };

    templates."caddy-victoriametrics.env" = {
      owner = "caddy";
      group = "caddy";
      mode = "0400";
      restartUnits = [ "caddy.service" ];
      content = ''
        VICTORIAMETRICS_write_passwd_hash=${
          config.secretspec.placeholder."victoriametrics/write_passwd_hash"
        }
      '';
    };
  };

  services.victoriametrics = {
    enable = true;
    listenAddress = "127.0.0.1:${toString victoriametricsPort}";
    retentionPeriod = "90d";
  };

  services.grafana = {
    enable = true;
    settings = {
      server = {
        protocol = "http";
        http_addr = "127.0.0.1";
        http_port = grafanaPort;
        domain = grafanaDomain;
        root_url = "https://${grafanaDomain}/";
        enforce_domain = true;
      };
      database = {
        type = "postgres";
        host = "/run/postgresql";
        name = "grafana";
        user = "grafana";
        ssl_mode = "disable";
      };
      security = {
        admin_user = "admin";
        admin_password = "$__file{${config.secretspec.secrets."grafana/admin_password".path}}";
        secret_key = "$__file{${config.secretspec.secrets."grafana/secret_key".path}}";
        cookie_secure = true;
        disable_gravatar = true;
        strict_transport_security = true;
      };
      users.allow_sign_up = false;
      "auth.anonymous".enabled = false;
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
        feedback_links_enabled = false;
      };
    };
    provision = {
      datasources.settings = {
        apiVersion = 1;
        datasources = [
          {
            name = "Fleet logs";
            uid = "fleet-loki";
            type = "loki";
            access = "proxy";
            url = "https://logs.diffumist.dev";
            editable = false;
          }
          {
            name = "VictoriaMetrics";
            uid = "victoriametrics";
            type = "prometheus";
            access = "proxy";
            url = "http://127.0.0.1:${toString victoriametricsPort}";
            isDefault = true;
            editable = false;
            jsonData = {
              httpMethod = "POST";
              timeInterval = "30s";
            };
          }
        ];
      };
      dashboards.settings = {
        apiVersion = 1;
        providers = [
          {
            name = "DN42";
            folder = "DN42";
            type = "file";
            disableDeletion = true;
            options.path = ./dashboards;
          }
        ];
      };
    };
  };

  my.services.postgresql.ensureLocalDatabases = [ "grafana" ];

  my.systemd.harden = [
    "grafana"
    "victoriametrics"
  ];
  # VictoriaMetrics reads /proc/meminfo to compute memory.allowedPercent.
  systemd.services.victoriametrics.serviceConfig.ProcSubset = "all";

  systemd.services.grafana = {
    requires = [
      "postgresql.service"
      "victoriametrics.service"
    ];
    after = [
      "postgresql.service"
      "victoriametrics.service"
    ];
  };

  my.services.caddy = {
    enable = true;
    virtualHosts = {
      ${grafanaDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
        oauth2ForwardAuth = "oauth.diffumist.dev";
      };
      ${metricsDomain} = {
        useCloudflareACME = true;
        ranetOnly = true;
      };
    };
  };
  services.caddy = {
    environmentFile = config.secretspec.templates."caddy-victoriametrics.env".path;
    virtualHosts = {
      ${grafanaDomain}.extraConfig = ''
        reverse_proxy 127.0.0.1:${toString grafanaPort}
      '';
      ${metricsDomain}.extraConfig = ''
        route {
          @remoteWrite {
            method POST
            path /api/v1/write
          }
          @health {
            method GET
            path /health
          }

          handle @remoteWrite {
            basic_auth {
              vmagent {$VICTORIAMETRICS_write_passwd_hash}
            }
            reverse_proxy 127.0.0.1:${toString victoriametricsPort}
          }

          handle @health {
            reverse_proxy 127.0.0.1:${toString victoriametricsPort}
          }

          respond 404
        }
      '';
    };
  };

  my.networking.usedTCPPorts = {
    grafana = grafanaPort;
    victoriametrics = victoriametricsPort;
  };
}
