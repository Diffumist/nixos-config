{
  pkgs,
  config,
  inputs,
  lib,
  ...
}:
let
  cfg = config.my.services.komari-agent;
in
{
  options.my.services.komari-agent.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "the Komari monitoring agent";
  };

  config = lib.mkIf cfg.enable {
    secretspec = {
      enable = true;
      secrets.komari_token = {
        description = "Komari agent token";
        providers = [ "sops-host" ];
      };

      templates."komari-agent.env" = {
        mode = "0400";
        restartUnits = [ "komari-agent.service" ];
        content = ''
          AGENT_TOKEN=${config.secretspec.placeholder.komari_token}
        '';
      };
    };

    my.systemd.harden = [ "komari-agent" ];

    systemd.services.komari-agent = {
      environment = {
        AGENT_ENDPOINT = "https://sla.qzz.io";
        AGENT_DISABLE_AUTO_UPDATE = "true";
        AGENT_DISABLE_WEB_SSH = "true";
        AGENT_MONTH_ROTATE = lib.mkDefault "1";
        AGENT_INTERVAL = "5";
        AGENT_MEMORY_REPORT_RAW_USED = "true";
      };
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        DynamicUser = true;
        # Needed for ICMP ping.
        AmbientCapabilities = [ "CAP_NET_RAW" ];
        CapabilityBoundingSet = [ "CAP_NET_RAW" ];
        # System telemetry reads /proc metrics, process counts, and netlink interface stats.
        ProcSubset = "all";
        ProtectProc = "default";
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
        ];
        # Persist cumulative network stats.
        StateDirectory = "komari-agent";
        WorkingDirectory = "/var/lib/komari-agent";
        ExecStart = "${lib.getExe pkgs.komari-agent} --include-mountpoint /nix";
        EnvironmentFile = config.secretspec.templates."komari-agent.env".path;
      };
    };
  };
}
