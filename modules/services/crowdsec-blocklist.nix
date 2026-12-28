{
  config,
  helpers,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.crowdsecBlocklist;
  caddyCfg = config.services.caddy;

  ranetActive = lib.filterAttrs (_: node: node.publicKey != null) config.my.services.ranet.nodes;
  inRanet = ranetActive ? ${hostName};
  hubNode = ranetActive.${cfg.hub.host};

  hasSsh = config.services.openssh.enable && config.services.openssh.ports != [ ];
  hasWeb = config.services.caddy.enable;

  sshPorts = config.services.openssh.ports;
  webTcpPorts =
    let
      ports = lib.filter (port: port != null) [
        caddyCfg.httpPort
        caddyCfg.httpsPort
      ];
    in
    if ports != [ ] then
      ports
    else
      [
        80
        443
      ];
  webUdpPorts =
    let
      ports = lib.optional (caddyCfg.httpsPort != null) caddyCfg.httpsPort;
    in
    if ports != [ ] then ports else [ 443 ];

  fmtPortSet = ports: "{ ${lib.concatMapStringsSep ", " toString ports} }";

  hubActive = cfg.hub.enable;
  syncActive = cfg.enable && inRanet && (hasSsh || hasWeb);

  hubDir = "/var/lib/crowdsec-blocklist-hub";
  syncDir = "/var/lib/crowdsec-blocklist";
  hubUrl = "http://${hubNode.ipv4}:${toString cfg.hub.port}/blocklist.txt";

  dropRules =
    lib.optionalString hasSsh ''
      tcp dport ${fmtPortSet sshPorts} ip saddr @block_v4 drop
      tcp dport ${fmtPortSet sshPorts} ip6 saddr @block_v6 drop
    ''
    + lib.optionalString hasWeb ''
      tcp dport ${fmtPortSet webTcpPorts} ip saddr @block_v4 drop
      tcp dport ${fmtPortSet webTcpPorts} ip6 saddr @block_v6 drop
      udp dport ${fmtPortSet webUdpPorts} ip saddr @block_v4 drop
      udp dport ${fmtPortSet webUdpPorts} ip6 saddr @block_v6 drop
    '';

  fetchScript = pkgs.writeShellApplication {
    name = "crowdsec-blocklist-fetch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
    ];
    text = ''
      out="${hubDir}/blocklist.txt"
      # CrowdSec Community BaaS enforces a 24h pull window per integration.
      if [ -s "$out" ]; then
        age=$(( $(date +%s) - $(stat -c %Y "$out") ))
        if [ "$age" -lt 86400 ]; then
          exit 0
        fi
      fi

      tmp=$(mktemp "${hubDir}/.blocklist.XXXXXX")
      trap 'rm -f "$tmp" "$tmp.clean"' EXIT

      curl --compressed -fsS --connect-timeout 15 --max-time 60 \
        -K ${lib.escapeShellArg config.secretspec.templates."crowdsec-fetch.curl".path} \
        -o "$tmp"

      awk '
        { gsub(/\r/, "") }
        /^[0-9]{1,3}(\.[0-9]{1,3}){3}(\/([0-9]|[12][0-9]|3[0-2]))?$/ ||
        /^[0-9a-fA-F:]+:[0-9a-fA-F:]+(\/([0-9]|[1-9][0-9]|1[01][0-9]|12[0-8]))?$/ {
          print
        }
      ' "$tmp" > "$tmp.clean"

      test -s "$tmp.clean"
      chmod 0644 "$tmp.clean"
      mv -f "$tmp.clean" "$out"
    '';
  };

  syncScript = pkgs.writeShellApplication {
    name = "crowdsec-blocklist-sync";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
      pkgs.nftables
    ];
    text = ''
      cache="${syncDir}/blocklist.txt"
      etag="${syncDir}/etag"

      apply_nft() {
        local src="$1"
        local nft_file
        nft_file=$(mktemp "${syncDir}/.rules.XXXXXX")
        trap 'rm -f "$nft_file"' RETURN

        local v4 v6
        v4=$(awk '/^[0-9]+\./ { printf "%s%s", sep, $0; sep = ", " }' "$src")
        v6=$(awk '/:/ { printf "%s%s", sep, $0; sep = ", " }' "$src")

        {
          cat <<'EOF'
      destroy table inet crowdsec_blocklist
      table inet crowdsec_blocklist {
        set block_v4 {
          type ipv4_addr
          flags interval
          auto-merge
      EOF
          if [ -n "$v4" ]; then
            printf '    elements = { %s }\n' "$v4"
          fi
          cat <<'EOF'
        }
        set block_v6 {
          type ipv6_addr
          flags interval
          auto-merge
      EOF
          if [ -n "$v6" ]; then
            printf '    elements = { %s }\n' "$v6"
          fi
          cat <<'EOF'
        }
        chain input {
          type filter hook input priority filter - 10; policy accept;
          iifname "lo" accept
          iifname "ranet-*" accept
          ct state established,related accept
      ${dropRules}  }
      }
      EOF
        } > "$nft_file"

        nft -f "$nft_file"
      }

      if ! nft list table inet crowdsec_blocklist >/dev/null 2>&1 && [ -s "$cache" ]; then
        apply_nft "$cache"
      fi

      tmp=$(mktemp "${syncDir}/.blocklist.XXXXXX")
      etag_new=$(mktemp "${syncDir}/.etag.XXXXXX")
      trap 'rm -f "$tmp" "$etag_new"' EXIT

      curl_args=(
        -fsS
        --connect-timeout 5
        --max-time 20
        --etag-save "$etag_new"
        -w '%{http_code}'
        -o "$tmp"
      )
      if [ -s "$etag" ] && [ -s "$cache" ]; then
        curl_args+=(--etag-compare "$etag")
      fi

      http_code=""
      if ! http_code=$(curl "''${curl_args[@]}" ${lib.escapeShellArg hubUrl}); then
        echo "crowdsec-blocklist-sync: hub fetch failed, keeping existing state" >&2
        exit 0
      fi

      if [ "$http_code" = "304" ]; then
        exit 0
      fi

      if [ ! -s "$tmp" ]; then
        echo "crowdsec-blocklist-sync: hub returned empty list, keeping existing state" >&2
        exit 0
      fi

      apply_nft "$tmp"
      mv -f "$tmp" "$cache"
      mv -f "$etag_new" "$etag"
    '';
  };
in
{
  options.my.services.crowdsecBlocklist = {
    enable = lib.mkEnableOption "CrowdSec blocklist nftables enforcement synced over ranet";

    hub = {
      enable = lib.mkEnableOption "CrowdSec blocklist upstream fetcher and ranet HTTP hub";

      host = lib.mkOption {
        type = lib.types.str;
        default = "cloudnium-lax";
        description = "Host name in ranet serving the cached CrowdSec blocklist.";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 9118;
        description = "Internal ranet HTTP port used by the blocklist hub.";
      };
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = !hubActive || inRanet;
          message = "my.services.crowdsecBlocklist.hub.enable requires this host to be enrolled in ranet.";
        }
        {
          assertion = !syncActive || ranetActive ? ${cfg.hub.host};
          message = "my.services.crowdsecBlocklist.hub.host (${cfg.hub.host}) must be enrolled in ranet.";
        }
      ];
    }

    (lib.mkIf (hubActive || syncActive) {
      users.users.crowdsec-blocklist = {
        isSystemUser = true;
        group = "crowdsec-blocklist";
      };
      users.groups.crowdsec-blocklist = { };
    })

    (lib.mkIf hubActive (
      let
        localRanet = ranetActive.${hostName};
      in
      {
        secretspec = {
          enable = true;
          providers.sops-crowdsec = "sops:../nixos-secrets/profiles/common/secrets/crowdsec.yaml";
          secrets = {
            integ_id = {
              description = "CrowdSec Blocklist Integration ID";
              providers = [ "sops-crowdsec" ];
            };
            username = {
              description = "CrowdSec Blocklist Integration username";
              providers = [ "sops-crowdsec" ];
            };
            password = {
              description = "CrowdSec Blocklist Integration password";
              providers = [ "sops-crowdsec" ];
            };
          };
          templates."crowdsec-fetch.curl" = {
            owner = "crowdsec-blocklist";
            group = "crowdsec-blocklist";
            mode = "0400";
            content = ''
              url = "https://admin.api.crowdsec.net/v1/integrations/${config.secretspec.placeholder.integ_id}/content"
              user = "${config.secretspec.placeholder.username}:${config.secretspec.placeholder.password}"
            '';
          };
        };

        systemd.tmpfiles.rules = [
          "d ${hubDir} 0755 crowdsec-blocklist crowdsec-blocklist -"
        ];

        systemd.services.crowdsec-blocklist-fetch = helpers.systemd.mkService {
          description = "Fetch CrowdSec blocklist snapshot";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            User = "crowdsec-blocklist";
            Group = "crowdsec-blocklist";
            StateDirectory = "crowdsec-blocklist-hub";
            StateDirectoryMode = "0755";
            ExecStart = lib.getExe fetchScript;
          };
        };

        systemd.timers.crowdsec-blocklist-fetch = {
          description = "Periodic CrowdSec blocklist upstream fetch";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "5m";
            OnUnitActiveSec = "25h";
          };
        };

        my.services.caddy.enable = true;
        services.caddy.virtualHosts."http://:${toString cfg.hub.port}".extraConfig = ''
          bind ${localRanet.ipv4} ${localRanet.ipv6}
          root * ${hubDir}
          @blocklist path /blocklist.txt
          handle @blocklist {
            file_server
          }
          respond 404
        '';
        systemd.services.caddy = {
          after = [ "ranet-ready.service" ];
          wants = [ "ranet-ready.service" ];
          serviceConfig.BindReadOnlyPaths = [ hubDir ];
        };

        networking.firewall.extraInputRules = ''
          iifname "ranet-*" tcp dport ${toString cfg.hub.port} accept
        '';
        my.networking.usedTCPPorts.crowdsec-blocklist = cfg.hub.port;
      }
    ))

    (lib.mkIf syncActive {
      systemd.services.crowdsec-blocklist-sync = helpers.systemd.mkService {
        description = "Sync CrowdSec blocklist from ranet hub into nftables";
        wantedBy = [ "multi-user.target" ];
        after = [
          "nftables.service"
          "ranet-ready.service"
        ];
        wants = [
          "nftables.service"
          "ranet-ready.service"
        ];
        unitConfig.ConditionCapability = "CAP_NET_ADMIN";
        serviceConfig = {
          Type = "oneshot";
          User = "crowdsec-blocklist";
          Group = "crowdsec-blocklist";
          StateDirectory = "crowdsec-blocklist";
          StateDirectoryMode = "0750";
          AmbientCapabilities = [ "CAP_NET_ADMIN" ];
          CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
            "AF_NETLINK"
          ];
          ExecStart = lib.getExe syncScript;
        };
      };

      systemd.timers.crowdsec-blocklist-sync = {
        description = "Periodic CrowdSec blocklist nftables sync";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "2m";
          OnUnitActiveSec = "6h";
          RandomizedDelaySec = "10m";
        };
      };
    })
  ];
}
