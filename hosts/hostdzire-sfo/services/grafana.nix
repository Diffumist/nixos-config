{
  config,
  inputs,
  ...
}:
let
  grafanaDomain = "grafana.diffumist.dev";
  dn42Domain = "grafana.diffumist.dn42";
  metricsDomain = "metrics.diffumist.dev";
  grafanaPort = 3000;
  victoriametricsPort = 8428;
  # VictoriaMetrics narrowed to the series the DN42 dashboards read; the only
  # data source of the Grafana organisation that anonymous visitors land in.
  dn42MetricsPort = 8430;
  # Grafana lets anonymous viewers create short links, a database write it has
  # no switch for; both the legacy and the app API take them.
  rejectShortUrlWrites = ''
    @shortUrlWrite {
      not method GET HEAD
      path /api/short-urls* /apis/shorturl.grafana.app/*
    }
    respond @shortUrlWrite 403
  '';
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
      "grafana/pocketid_client_secret" = {
        description = "Grafana Pocket ID client secret";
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
    # Far above what any dashboard needs (a few MiB); stops one request for
    # every series at a tiny step from allocating gigabytes here and in Grafana.
    extraOptions = [ "-search.maxMemoryPerQuery=128MiB" ];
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
      # Pocket ID is the only way in: no password form, no basic auth.
      auth.disable_login_form = true;
      "auth.basic".enabled = false;
      # Visitors without a session see the "DN42" organisation, which holds a
      # copy of the DN42 dashboards and no other data source. The organisation
      # lives in the database and was made by hand.
      "auth.anonymous" = {
        enabled = true;
        org_name = "DN42";
        org_role = "Viewer";
        hide_version = true;
      };
      "auth.generic_oauth" = {
        enabled = true;
        name = "Pocket ID";
        client_id = "grafana";
        client_secret = "$__file{${config.secretspec.secrets."grafana/pocketid_client_secret".path}}";
        scopes = "openid profile email groups";
        auth_url = "https://id.418.cat/authorize";
        token_url = "https://id.418.cat/api/oidc/token";
        api_url = "https://id.418.cat/api/oidc/userinfo";
        use_pkce = true;
        allow_sign_up = false;
        login_attribute_path = "preferred_username";
        role_attribute_path = "contains(groups[*], 'diffumist') && 'GrafanaAdmin'";
        role_attribute_strict = true;
        allow_assign_grafana_admin = true;
        # Without a mapping every login resets the user to the default
        # organisation only, dropping them from "DN42". Saving this provider in
        # the Grafana UI stores a copy in the database that shadows this block.
        org_attribute_path = "groups";
        org_mapping = "diffumist:1:Admin diffumist:2:Admin";
      };
      # Scrapes are 30s apart, so refreshing faster only repeats queries.
      dashboards.min_refresh_interval = "30s";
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
          {
            name = "VictoriaMetrics";
            uid = "victoriametrics";
            orgId = 2;
            type = "prometheus";
            access = "proxy";
            url = "http://127.0.0.1:${toString dn42MetricsPort}";
            isDefault = true;
            editable = false;
            jsonData = {
              httpMethod = "GET";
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
          {
            name = "DN42 public";
            orgId = 2;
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
      };
      ${dn42Domain} = { };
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
        ${rejectShortUrlWrites}
        reverse_proxy 127.0.0.1:${toString grafanaPort}
      '';
      # The same Grafana for visitors inside DN42. It answers to one domain
      # only, so it is handed the clearnet one; signing in leads there too.
      ${dn42Domain}.extraConfig = ''
        tls {
          issuer acme {
            dir https://acme.burble.dn42/v1/dn42/acme/directory
            email services@diffumist.me
          }
        }
        # Caddy listens on the public address as well, where this name would
        # be a way around Cloudflare.
        @not_dn42 not remote_ip 172.20.0.0/14 172.31.0.0/16 fd00::/8
        abort @not_dn42
        ${rejectShortUrlWrites}
        reverse_proxy 127.0.0.1:${toString grafanaPort} {
          header_up Host ${grafanaDomain}
        }
      '';
      "http://127.0.0.1:${toString dn42MetricsPort}".extraConfig = ''
        bind 127.0.0.1
        # GET only: VictoriaMetrics lets a POST body override the URL's
        # single-valued arguments, the timeout set below among them.
        @read {
          method GET
          path /api/v1/query /api/v1/query_range /api/v1/labels /api/v1/label/*/values /api/v1/series
        }
        handle @read {
          # VictoriaMetrics ANDs every extra_filters[] it is given, so a
          # caller can narrow this further but not widen it.
          uri query +extra_filters[] "\{__name__=~\"bird_.*|dn42_.*\" or __name__=~\"node_network_(receive|transmit)_(bytes|drop|errs)_total\",device=~\"wg-.*\" or __name__=\"node_textfile_mtime_seconds\",file=\"/run/dn42-flap-metrics/flap.prom\" or __name__=\"up\",job=\"integrations/bird_exporter\"\}"
          # The slowest dashboard query over the whole retention takes 0.5s.
          uri query timeout 5s
          # At most four queries at once from the public side, half of what
          # VictoriaMetrics runs; the rest wait up to 5s, then get a 503.
          reverse_proxy 127.0.0.1:${toString victoriametricsPort} {
            unhealthy_request_count 4
            lb_try_duration 5s
          }
        }
        respond 404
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

  my.services.dn42.mesh.extraInputRules = ''
    tcp dport { 80, 443 } accept
    udp dport 443 accept
  '';

  my.networking.usedTCPPorts = {
    grafana = grafanaPort;
    victoriametrics = victoriametricsPort;
    victoriametrics-dn42 = dn42MetricsPort;
  };
}
