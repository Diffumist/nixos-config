{
  config,
  helpers,
  inputs,
  lib,
  ...
}:
let
  cfg = config.my.services.monitoring-agent;
  nodeExporter = config.my.services.prometheus-node;
  alloyPort = 12345;
  vmagentPort = 8429;
in
{
  options.my.services.monitoring-agent = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "the node metrics collection agent";
    };

    scrapeInterval = lib.mkOption {
      type = lib.types.str;
      default = "30s";
      description = "Interval between node exporter scrapes.";
    };

    extraLabels = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        fleet = "vps";
      };
      description = "Additional labels attached to every metric from this host.";
    };

    extraScrapeConfigs = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "Additional Prometheus scrape_configs appended to vmagent.";
    };
  };

  config = lib.mkIf cfg.enable {
    secretspec = {
      enable = true;
      secrets = {
        "victoriametrics/write_passwd" = {
          description = "VictoriaMetrics remote write password";
          providers = [ "sops-common" ];
          restartUnits = [ "vmagent.service" ];
        };
        loki_write_passwd = {
          description = "Loki remote write password";
          providers = [ "sops-common" ];
          restartUnits = [ "alloy.service" ];
        };
      };
    };

    my.systemd.harden = [ "alloy" ];
    services.alloy = {
      enable = true;
      extraFlags = [
        "--disable-reporting"
        "--server.http.listen-addr=127.0.0.1:${toString alloyPort}"
      ];
    };
    systemd.services.alloy.serviceConfig.LoadCredential = [
      "loki-password:${config.secretspec.secrets.loki_write_passwd.path}"
    ];
    environment.etc."alloy/config.alloy".text = ''
      loki.source.journal "system" {
        labels        = { instance = "${config.networking.hostName}" }
        relabel_rules = loki.relabel.journal.rules
        forward_to    = [loki.process.tripwire.receiver]
      }

      loki.relabel "journal" {
        forward_to = []
        rule {
          source_labels = ["__journal__systemd_unit"]
          regex         = "alloy\\.service"
          action        = "drop"
        }
        rule {
          source_labels = ["__journal__systemd_unit"]
          target_label  = "unit"
        }
        rule {
          source_labels = ["__journal_priority_keyword"]
          target_label  = "level"
        }
        rule {
          source_labels = ["__journal__transport"]
          target_label  = "transport"
        }
      }

      loki.process "tripwire" {
        forward_to = [loki.write.fleet.receiver]

        stage.match {
          selector = "{transport=\"kernel\"} |= \"ranet-tripwire kind=\""

          stage.regex {
            expression = "^ranet-tripwire kind=(?P<kind>[a-z]+):.* SRC=(?P<src>\\S+)"
          }

          stage.regex {
            expression = "^ranet-tripwire kind=probe: .* DPT=(?P<dport>[0-9]+)"
          }

          stage.labels {
            values = {
              kind  = "",
              src   = "",
              dport = "",
            }
          }

          stage.metrics {
            metric.counter {
              name              = "ranet_tripwire_events_total"
              description       = "Count of ranet nftables tripwire events"
              source            = "kind"
              action            = "inc"
              max_idle_duration = "15m"
            }
          }
        }

        stage.label_drop {
          values = ["transport", "kind", "src", "dport"]
        }
      }

      loki.write "fleet" {
        endpoint {
          url = "https://logs.diffumist.dev/loki/api/v1/push"
          basic_auth {
            username      = "alloy"
            password_file = sys.env("CREDENTIALS_DIRECTORY") + "/loki-password"
          }
        }
      }
    '';

    my.services.prometheus-node = {
      enable = true;
      listenAddress = "127.0.0.1";
      openFirewall = false;
    };

    services.vmagent = {
      enable = true;
      openFirewall = false;
      extraArgs = [ "-httpListenAddr=127.0.0.1:${toString vmagentPort}" ];
      remoteWrite = {
        url = "https://metrics.diffumist.dev/api/v1/write";
        basicAuthUsername = "vmagent";
        basicAuthPasswordFile = config.secretspec.secrets."victoriametrics/write_passwd".path;
      };
      prometheusConfig = {
        global = {
          scrape_interval = cfg.scrapeInterval;
          scrape_timeout = "10s";
        };
        scrape_configs = [
          {
            job_name = "integrations/node_exporter";
            static_configs = [
              {
                targets = [ "127.0.0.1:${toString nodeExporter.port}" ];
                labels = cfg.extraLabels // {
                  instance = config.networking.hostName;
                };
              }
            ];
            metric_relabel_configs = [
              {
                source_labels = [
                  "__name__"
                  "state"
                ];
                regex = "node_systemd_unit_state;(activating|deactivating|inactive)";
                action = "drop";
              }
            ];
          }
          {
            job_name = "integrations/ranet_tripwire";
            static_configs = [
              {
                targets = [ "127.0.0.1:${toString alloyPort}" ];
                labels = cfg.extraLabels // {
                  instance = config.networking.hostName;
                };
              }
            ];
            metric_relabel_configs = [
              {
                source_labels = [ "__name__" ];
                regex = "loki_process_custom_ranet_tripwire_events_total";
                action = "keep";
              }
              {
                regex = "exported_instance|level|unit|component_id|component_path|transport";
                action = "labeldrop";
              }
            ];
          }
        ]
        ++ cfg.extraScrapeConfigs;
      };
    };

    systemd.services.vmagent = helpers.systemd.mkService {
      wants = [ "prometheus-node-exporter.service" ];
      after = [ "prometheus-node-exporter.service" ];
    };

    my.networking.usedTCPPorts = {
      alloy = alloyPort;
      vmagent = vmagentPort;
    };
  };
}
