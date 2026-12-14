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
  roaUrl = "http://${formatHostPort cfg.serverAddress httpPort}/flaps/active/roa";
  dummyPrefix = "192.0.2.0/24";
  collectMetrics =
    config.my.services.dn42.metrics.enable && config.my.services.monitoring-agent.enable;

  # StayRTR returns RTR "No Data Available" when the VRP set is empty, leaving the
  # last active flap ROA stuck in BIRD until rtr.expire. Injecting a dummy RFC 5737
  # prefix outside DN42 keeps the VRP set non-empty so cleared flaps withdraw immediately.
  slurmFile = pkgs.writeText "flapalerted-slurm.json" (
    builtins.toJSON {
      slurmVersion = 1;
      validationOutputFilters = {
        prefixFilters = [ ];
        bgpsecFilters = [ ];
      };
      locallyAddedAssertions = {
        prefixAssertions = [
          {
            asn = 0;
            prefix = dummyPrefix;
            maxPrefixLength = 24;
            comment = "Dummy entry so StayRTR never serves an empty VRP set";
          }
        ];
        bgpsecAssertions = [ ];
      };
    }
  );

  flapMetrics = pkgs.writeShellApplication {
    name = "dn42-flap-metrics";
    runtimeInputs = [
      config.services.bird.package
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
      pkgs.jq
    ];
    text = ''
      output="$RUNTIME_DIRECTORY/flap.prom"
      {
        birdc -r 'show route table master4 table master6 where COMM_FLAPPING ~ bgp_community' |
          awk '/^[[:xdigit:].:]+\/[0-9]+[[:space:]]/ { prefixes[$1] = 1 }
               END { print "dn42_flap_suppressed_prefixes", length(prefixes) }'

        status=0
        if expected=$(curl -gfsS --max-time 5 ${lib.escapeShellArg roaUrl} |
          jq -er '[.roas[].prefix, "${dummyPrefix}"] | unique | join("\n")'); then
          awk '$1 != "${dummyPrefix}" { if (/:/) ipv6++; else ipv4++ }
               END {
                 print "dn42_flap_active_prefixes{ip_version=\"IPv4\"}", ipv4+0
                 print "dn42_flap_active_prefixes{ip_version=\"IPv6\"}", ipv6+0
               }' <<< "$expected"

          installed=$(birdc -r 'show route table roa_flap_v4 table roa_flap_v6' |
            awk '$2 == "AS0" { sub(/-.*/, "", $1); print $1 }' | LC_ALL=C sort -u)
          status=$(birdc -r 'show protocols' | awk '
            $NF == "Established" { up[$1] = 1 }
            END { print !up["flapalerted"] ? 1 : !up["rpki_flapalerted"] ? 2 : 3 }')
          if [[ "$status" == 3 && "$expected" == "$installed" ]]; then
            status=4
          fi
        fi
        echo "dn42_flap_sync_status $status"
      } > "$output.tmp"
      mv "$output.tmp" "$output"
    '';
  };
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
            -historyEnable \
            -historyDir /var/lib/flapalerted/history \
            -historyRetention 720h \
            -historyMaxCount 1000 \
            -routeChangeCounter 2000 \
            -overThresholdTarget 5 \
            -underThresholdTarget 30
        '';
        serviceConfig = {
          DynamicUser = true;
          StateDirectory = "flapalerted";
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
          --cache ${roaUrl} \
          --slurm ${slurmFile} \
          --slurm.refresh=false \
          --refresh 30 \
          --loglevel warn \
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

    services.prometheus.exporters.node.extraFlags = lib.mkIf collectMetrics [
      "--collector.textfile.directory=/run/dn42-flap-metrics"
    ];

    users.users.dn42-flap-metrics = lib.mkIf collectMetrics {
      isSystemUser = true;
      group = "dn42-flap-metrics";
    };
    users.groups.dn42-flap-metrics = lib.mkIf collectMetrics { };

    systemd.services.dn42-flap-metrics = lib.mkIf collectMetrics (
      helpers.systemd.mkService {
        description = "Collect DN42 FlapAlerted and BIRD damping metrics";
        after = [ "bird.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe flapMetrics;
          # A fixed user, not DynamicUser: that would put the runtime directory
          # under /run/private (0700 root), where node_exporter cannot read it.
          User = "dn42-flap-metrics";
          Group = "dn42-flap-metrics";
          SupplementaryGroups = [ "bird" ];
          UMask = "0022";
          RuntimeDirectory = "dn42-flap-metrics";
          RuntimeDirectoryPreserve = "yes";
          TimeoutStartSec = "20s";
        };
      }
    );

    systemd.timers.dn42-flap-metrics = lib.mkIf collectMetrics {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitActiveSec = "30s";
        AccuracySec = "1s";
      };
    };
  };
}
