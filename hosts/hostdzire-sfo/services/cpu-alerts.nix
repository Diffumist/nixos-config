{ config, ... }:
{
  my.systemd.harden = [
    "alertmanager"
    "vmalert-fleet"
  ];
  services.vmalert.instances.fleet = {
    enable = true;
    settings = {
      "datasource.url" = "http://127.0.0.1:8428";
      "notifier.url" = [ "http://127.0.0.1:9093" ];
      httpListenAddr = "127.0.0.1:8880";
    };
    rules.groups = [
      {
        name = "fleet-cpu";
        interval = "30s";
        rules = [
          {
            alert = "HostCPUHigh";
            expr = ''
              100 * avg by (instance) (sum without (mode) (
                rate(node_cpu_seconds_total{job="integrations/node_exporter",mode=~"user|nice|system|irq|softirq"}[5m])
              )) > 90
            '';
            for = "10m";
            annotations.summary = ''CPU 执行时间占比 {{ printf "%.1f" $value }}%'';
          }
          {
            alert = "HostCPUStealHigh";
            expr = ''
              100 * avg by (instance) (
                rate(node_cpu_seconds_total{job="integrations/node_exporter",mode="steal"}[5m])
              ) > 10
            '';
            for = "10m";
            annotations.summary = ''CPU steal {{ printf "%.1f" $value }}%'';
          }
        ];
      }
    ];
  };

  secretspec = {
    enable = true;
    providers.sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
    secrets."ntfy/in_pub_token" = {
      description = "ntfy write-only access token for in-* topics";
      providers = [ "sops-ntfy" ];
    };
    templates."alertmanager.env" = {
      restartUnits = [ "alertmanager.service" ];
      content = ''
        NTFY_IN_PUB_TOKEN=${config.secretspec.placeholder."ntfy/in_pub_token"}
      '';
    };
  };
  services.prometheus.alertmanager = {
    enable = true;
    listenAddress = "127.0.0.1";
    extraFlags = [ "--cluster.listen-address=" ];
    environmentFile = config.secretspec.templates."alertmanager.env".path;
    configuration = {
      route = {
        receiver = "ntfy-svc";
        group_by = [
          "instance"
          "alertname"
        ];
        routes = [
          {
            matchers = [ ''alertname=~"Domain.*"'' ];
            receiver = "ntfy-net";
            group_by = [
              "domain"
              "alertname"
            ];
            repeat_interval = "24h";
          }
        ];
      };
      receivers = [
        {
          name = "ntfy-svc";
          webhook_configs = [
            {
              url = "https://ntfy.diffumist.me";
              send_resolved = true;
              http_config.authorization.credentials = "$NTFY_IN_PUB_TOKEN";
              payload = {
                topic = "in-svc";
                tags = [
                  "alertmanager"
                  "fleet-cpu"
                ];
                title = ''{{ if eq .Status "firing" }}告警{{ else }}恢复{{ end }} · {{ .GroupLabels.instance }}'';
                message = ''{{ .GroupLabels.alertname }}{{ if eq .Status "firing" }} · {{ .CommonAnnotations.summary }}{{ end }}'';
              };
            }
          ];
        }
        {
          name = "ntfy-net";
          webhook_configs = [
            {
              url = "https://ntfy.diffumist.me";
              send_resolved = true;
              http_config.authorization.credentials = "$NTFY_IN_PUB_TOKEN";
              payload = {
                topic = "in-net";
                tags = [
                  "alertmanager"
                  "domain"
                ];
                title = ''{{ if eq .Status "firing" }}告警{{ else }}恢复{{ end }} · {{ .GroupLabels.domain }}'';
                message = ''{{ .GroupLabels.alertname }}{{ if eq .Status "firing" }} · {{ .CommonAnnotations.summary }}{{ end }}'';
              };
            }
          ];
        }
      ];
    };
  };

  my.networking.usedTCPPorts = {
    vmalert = 8880;
    alertmanager = 9093;
  };
}
