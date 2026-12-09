{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  inherit (helpers.network) formatHostPort;
  cfg = config.my.services.dn42.flapDamping;

  bgpPort = 11790;
  httpPort = 11791;
  rtrPort = 11792;
  metricsPort = 11793;
in
{
  options.my.services.dn42.flapDamping = {
    enable = lib.mkEnableOption "DN42 flap damping via FlapAlerted";

    runServer = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Run the central FlapAlerted instance on this host.";
    };

    serverAddress = lib.mkOption {
      type = lib.types.str;
      description = "Address of the central FlapAlerted instance.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.networking.dn42.enable;
        message = "my.services.dn42.flapDamping requires networking.dn42.enable.";
      }
      {
        assertion = config.networking.dn42.roa.enable;
        message = "my.services.dn42.flapDamping requires networking.dn42.roa.enable.";
      }
    ];

    networking.firewall.extraInputRules = lib.mkIf cfg.runServer ''
      iifname "wg-*" tcp dport { ${toString bgpPort}, ${toString httpPort} } accept
    '';

    my.services.dn42.mesh.extraInputRules = lib.mkIf cfg.runServer ''
      tcp dport { ${toString bgpPort}, ${toString httpPort} } accept
    '';

    my.networking.usedTCPPorts = {
      stayrtr = rtrPort;
      stayrtr-metrics = metricsPort;
    }
    // lib.optionalAttrs cfg.runServer {
      flapalerted-bgp = bgpPort;
      flapalerted-http = httpPort;
    };

    systemd.network.networks."10-dn42-dummy".address = lib.mkIf cfg.runServer [
      "${cfg.serverAddress}/128"
    ];

    services.bird.config = lib.mkBefore ''
      roa4 table roa_flap_v4;
      roa6 table roa_flap_v6;

      protocol rpki rpki_flapalerted {
        roa4 { table roa_flap_v4; };
        roa6 { table roa_flap_v6; };
        remote 127.0.0.1 port ${toString rtrPort};
        max version 1;
        retry keep 10;
      }

      protocol bgp flapalerted {
        local as ${toString config.networking.dn42.asn};
        neighbor ${cfg.serverAddress} as ${toString config.networking.dn42.asn} port ${toString bgpPort};
        source address ${config.networking.dn42.ipv6.address};
        enable extended messages on;
        multihop;

        ipv4 {
          add paths on;
          export all;
          export table on;
          import none;
        };
        ipv6 {
          add paths on;
          export all;
          export table on;
          import none;
        };
      }
    '';

    systemd.services.flapalerted = lib.mkIf cfg.runServer (
      helpers.systemd.mkService {
        description = "FlapAlerted";
        before = [ "bird.service" ];
        after = [ "network.target" ];
        wantedBy = [ "multi-user.target" ];
        script = ''
          exec ${lib.getExe pkgs.flap-alerted} \
            --asn ${toString config.networking.dn42.asn} \
            --bgpListenAddress ${formatHostPort cfg.serverAddress bgpPort} \
            --httpAPIListenAddress ${formatHostPort cfg.serverAddress httpPort} \
            -routeChangeCounter 2000 \
            -overThresholdTarget 5 \
            -underThresholdTarget 30
        '';
        serviceConfig = {
          DynamicUser = true;
          Restart = "always";
          RestartSec = "3s";
        };
      }
    );

    systemd.services.stayrtr-flapalerted = helpers.systemd.mkService {
      description = "StayRTR for FlapAlerted";
      before = [ "bird.service" ];
      after = [ "network.target" ] ++ lib.optionals cfg.runServer [ "flapalerted.service" ];
      wants = lib.optionals cfg.runServer [ "flapalerted.service" ];
      wantedBy = [ "multi-user.target" ];
      script = ''
        exec ${lib.getExe pkgs.stayrtr} \
          --bind 127.0.0.1:${toString rtrPort} \
          --metrics.addr 127.0.0.1:${toString metricsPort} \
          --cache http://${formatHostPort cfg.serverAddress httpPort}/flaps/active/roa \
          --rtr.expire 3600 \
          --rtr.refresh 300 \
          --rtr.retry 300
      '';
      serviceConfig = {
        DynamicUser = true;
        Restart = "always";
        RestartSec = "3s";
      };
    };
  };
}
