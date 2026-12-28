{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  port = 9222;
  yamlFormat = pkgs.formats.yaml { };
  configFile = yamlFormat.generate "domain-exporter.yaml" {
    domains = [
      {
        name = "diffumist.me";
        host = "whois.nic.me";
      }
      { name = "diffumist.moe"; }
      { name = "diffumist.dev"; }
      {
        name = "diffumist.io";
        host = "whois.nic.io";
      }
      { name = "mux.im"; }
      { name = "418.cat"; }
      { name = "503418.xyz"; }
    ];
  };
in
{
  systemd.services.prometheus-domain-exporter = helpers.systemd.mkService {
    description = "Prometheus domain expiration exporter";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      DynamicUser = true;
      ExecStart = "${lib.getExe pkgs.prometheus-domain-exporter} --bind=127.0.0.1:${toString port} --config=${configFile} --cache=24h --timeout=15s";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  my.services.observability.extraScrapeConfigs = [
    {
      job_name = "integrations/domain_exporter";
      scrape_interval = "5m";
      static_configs = [
        {
          targets = [ "127.0.0.1:${toString port}" ];
        }
      ];
    }
  ];

  systemd.services.vmagent = lib.mkIf config.my.services.observability.enable {
    wants = [ "prometheus-domain-exporter.service" ];
    after = [ "prometheus-domain-exporter.service" ];
  };

  services.vmalert.instances.fleet.rules.groups = [
    {
      name = "domain-expiry";
      interval = "5m";
      rules = [
        {
          alert = "DomainExpiringSoon";
          expr = ''
            domain_expiry_days{job="integrations/domain_exporter"} < 30
            and domain_probe_success{job="integrations/domain_exporter"} == 1
          '';
          for = "30m";
          annotations.summary = ''域名剩余 {{ printf "%.0f" $value }} 天到期'';
        }
        {
          alert = "DomainProbeFailed";
          expr = ''domain_probe_success{job="integrations/domain_exporter"} == 0'';
          for = "6h";
          annotations.summary = "域名到期探测连续失败";
        }
      ];
    }
  ];

  my.networking.usedTCPPorts.prometheus-domain-exporter = port;
}
