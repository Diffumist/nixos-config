{ config, ... }:
let
  mkTripwireReceiver =
    {
      name,
      severity,
      label,
      priority,
    }:
    {
      inherit name;
      webhook_configs = [
        {
          url = "https://ntfy.diffumist.me";
          send_resolved = false;
          http_config.authorization.credentials = "$NTFY_IN_PUB_TOKEN";
          payload = {
            topic = "in-net";
            inherit priority;
            tags = [
              "alertmanager"
              "ranet-tripwire"
              severity
            ];
            title = "ranet 绊线 [${label}] · {{ .GroupLabels.instance }}";
            message = "{{ .GroupLabels.alertname }} · {{ .CommonAnnotations.summary }}（详情查 Loki：ranet-tripwire）";
          };
        }
      ];
    };
in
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
      {
        name = "ranet-tripwire";
        interval = "30s";
        rules = [
          {
            alert = "RanetLateralSSH";
            expr = ''
              sum by (instance, src) (
                increase(loki_process_custom_ranet_tripwire_events_total{kind="ssh"}[5m])
              ) >= 1
            '';
            labels.severity = "critical";
            annotations.summary = ''经 ranet 隧道发起 SSH 连接：来源 {{ $labels.src }}（5m 内 {{ printf "%.0f" $value }} 次）'';
          }
          {
            alert = "RanetForwardViolation";
            expr = ''
              sum by (instance, src) (
                increase(loki_process_custom_ranet_tripwire_events_total{kind="fwd"}[5m])
              ) >= 1
            '';
            labels.severity = "critical";
            annotations.summary = ''跨 ranet 边界转发被拦截：来源 {{ $labels.src }}（5m 内 {{ printf "%.0f" $value }} 次）'';
          }
          {
            alert = "RanetRunnerEgressViolation";
            expr = ''
              sum by (instance, src) (
                increase(loki_process_custom_ranet_tripwire_events_total{kind="runner"}[5m])
              ) >= 1
            '';
            labels.severity = "critical";
            annotations.summary = ''forgejo-runner 越界访问 ranet/metadata 被拦截：来源 {{ $labels.src }}（5m 内 {{ printf "%.0f" $value }} 次）'';
          }
          {
            alert = "RanetPortScan";
            expr = ''
              count by (instance, src) (
                increase(loki_process_custom_ranet_tripwire_events_total{kind="probe",dport!=""}[5m]) > 0
              ) >= 5
            '';
            labels.severity = "high";
            annotations.summary = "ranet 端口扫描：来源 {{ $labels.src }}（5 分钟内探测了 {{ $value }} 个不同端口）";
          }
          {
            alert = "RanetUnauthorizedProbe";
            expr = ''
              count by (instance, src) (
                increase(loki_process_custom_ranet_tripwire_events_total{kind="probe",dport!=""}[5m]) > 0
              ) >= 2
            '';
            labels.severity = "low";
            annotations.summary = "ranet 未授权端口探测：来源 {{ $labels.src }}（5 分钟内探测了 {{ $value }} 个不同端口）";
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
          {
            matchers = [ ''alertname=~"Ranet.*"'' ];
            receiver = "ntfy-net-tripwire-low";
            group_by = [
              "instance"
              "src"
              "alertname"
            ];
            group_wait = "15s";
            group_interval = "5m";
            repeat_interval = "1h";
            routes = [
              {
                matchers = [ ''severity="critical"'' ];
                receiver = "ntfy-net-tripwire-critical";
              }
              {
                matchers = [ ''severity="high"'' ];
                receiver = "ntfy-net-tripwire-high";
              }
            ];
          }
        ];
      };
      inhibit_rules = [
        {
          source_matchers = [ ''alertname="RanetPortScan"'' ];
          target_matchers = [ ''alertname="RanetUnauthorizedProbe"'' ];
          equal = [
            "instance"
            "src"
          ];
        }
      ];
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
        (mkTripwireReceiver {
          name = "ntfy-net-tripwire-critical";
          severity = "critical";
          label = "紧急";
          priority = 5;
        })
        (mkTripwireReceiver {
          name = "ntfy-net-tripwire-high";
          severity = "high";
          label = "高危";
          priority = 4;
        })
        (mkTripwireReceiver {
          name = "ntfy-net-tripwire-low";
          severity = "low";
          label = "低";
          priority = 2;
        })
      ];
    };
  };

  my.networking.usedTCPPorts = {
    vmalert = 8880;
    alertmanager = 9093;
  };
}
