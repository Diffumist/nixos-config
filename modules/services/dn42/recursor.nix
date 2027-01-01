{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.dn42.recursor;
  meshCfg = config.my.services.dn42.mesh;
  enabled = cfg.enable && config.networking.dn42.enable;

  iface = "dn42-dns";
  dnsPort = 53;
  probePort = 5353;

  # Parse DN42 TLD & reverse delegation servers directly from the pinned registry.
  delegationFile = builtins.readFile "${meshCfg.roaRegistry}/data/dns/delegation-servers.dn42";
  delegationAddrs = lib.pipe (lib.splitString "\n" delegationFile) [
    (map (builtins.match "^nserver:[[:space:]]+[^[:space:]]+[[:space:]]+([^[:space:]]+)[[:space:]]*$"))
    (builtins.filter (m: m != null))
    (map builtins.head)
  ];

  dn42Zones = [
    "dn42."
    "20.172.in-addr.arpa."
    "21.172.in-addr.arpa."
    "22.172.in-addr.arpa."
    "23.172.in-addr.arpa."
    "d.f.ip6.arpa."
  ];

  # PowerDNS and Knot bind unicast IPs on port 53; skip host-wide port 53 claim when co-hosted.
  hasAuthoritativeDns = config.services.powerdns.enable || config.services.knot.enable;

  withdrawAddrs = pkgs.writeShellApplication {
    name = "dn42-recursor-withdraw";
    runtimeInputs = [ pkgs.iproute2 ];
    text = ''
      ip -4 addr del "${cfg.ipv4}/32" dev "${iface}" 2>/dev/null || true
      ip -6 addr del "${cfg.ipv6}/128" dev "${iface}" 2>/dev/null || true
    '';
  };

  healthcheckScript = pkgs.writeShellApplication {
    name = "dn42-recursor-healthcheck";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.dig
      pkgs.iproute2
    ];
    text = ''
      iface="${iface}"
      v4="${cfg.ipv4}/32"
      v6="${cfg.ipv6}/128"
      announced=0
      failures=0

      withdraw() {
        ip -4 addr del "$v4" dev "$iface" 2>/dev/null || true
        ip -6 addr del "$v6" dev "$iface" 2>/dev/null || true
        announced=0
      }

      announce() {
        ip -4 addr replace "$v4" dev "$iface"
        ip -6 addr replace "$v6" dev "$iface" nodad
        announced=1
      }

      trap 'withdraw; exit 0' TERM INT EXIT

      while true; do
        if dig +time=2 +tries=1 +short @127.0.0.1 -p ${toString probePort} dn42 SOA | grep -q .; then
          failures=0
          if [[ "$announced" -eq 0 ]]; then
            announce
          fi
        else
          failures=$((failures + 1))
          if [[ "$announced" -eq 1 && "$failures" -ge 3 ]]; then
            withdraw
          fi
        fi
        sleep 10
      done
    '';
  };
in
{
  options.my.services.dn42.recursor = {
    enable = lib.mkEnableOption "DN42-only Anycast recursive DNS (Unbound + OSPF healthcheck)";

    ipv4 = lib.mkOption {
      type = lib.types.str;
      default = "172.22.64.94";
      description = "Anycast IPv4 address (/32) served by this recursor within the DN42 prefix.";
    };

    ipv6 = lib.mkOption {
      type = lib.types.str;
      default = "fd22:1056:95a4::53";
      description = "Anycast IPv6 address (/128) served by this recursor within the DN42 prefix.";
    };
  };

  config = lib.mkIf enabled {
    assertions = [
      {
        assertion = delegationAddrs != [ ];
        message = "my.services.dn42.recursor: failed to parse nserver addresses from delegation-servers.dn42.";
      }
    ];

    systemd.network.netdevs."15-${iface}" = {
      netdevConfig = {
        Name = iface;
        Kind = "dummy";
      };
    };

    systemd.network.networks."15-${iface}" = {
      matchConfig.Name = iface;
      networkConfig = {
        KeepConfiguration = "static";
        ConfigureWithoutCarrier = true;
      };
      linkConfig.ActivationPolicy = "always-up";
    };

    services.bird.config = lib.mkAfter ''
      protocol direct dn42_dns_direct {
        ipv4;
        ipv6;
        interface "${iface}";
      }
    '';

    services.unbound = {
      enable = true;
      resolveLocalQueries = false;
      enableRootTrustAnchor = false;
      settings = {
        server = {
          interface = [
            "${cfg.ipv4}@${toString dnsPort}"
            "${cfg.ipv6}@${toString dnsPort}"
            "127.0.0.1@${toString probePort}"
          ];
          # Source upstream queries from the node's unicast DN42 IP so replies return here.
          outgoing-interface = [
            config.networking.dn42.ipv4.address
            config.networking.dn42.ipv6.address
          ];
          ip-freebind = true;
          do-ip4 = true;
          do-ip6 = true;
          do-udp = true;
          do-tcp = true;
          module-config = ''"iterator"'';
          num-threads = 2;
          so-reuseport = true;
          msg-cache-size = "16m";
          rrset-cache-size = "32m";
          cache-min-ttl = 60;
          prefetch = true;
          qname-minimisation = true;
          harden-glue = true;
          harden-below-nxdomain = true;
          hide-identity = true;
          hide-version = true;
          unblock-lan-zones = true;
          insecure-lan-zones = true;
          ratelimit = 1000;
          ip-ratelimit = 100;
          access-control = [
            "0.0.0.0/0 refuse"
            "::/0 refuse"
            "127.0.0.0/8 allow"
            "::1/128 allow"
            "10.0.0.0/8 allow"
            "172.20.0.0/14 allow"
            "172.31.0.0/16 allow"
            "fd00::/8 allow"
          ];
          # Refuse clearnet recursion; allow only DN42 forward and reverse zones.
          local-zone = [ ". refuse" ] ++ map (zone: ''"${zone}" transparent'') dn42Zones;
        };

        stub-zone = map (zone: {
          name = zone;
          stub-addr = delegationAddrs;
          stub-prime = true;
        }) dn42Zones;
      };
    };

    my.systemd.harden = [
      "unbound"
      "dn42-recursor-healthcheck"
    ];

    systemd.services.unbound = {
      after = [
        "systemd-networkd.service"
        "bird.service"
      ];
      serviceConfig = {
        AmbientCapabilities = [
          ""
          "CAP_NET_BIND_SERVICE"
        ];
        CapabilityBoundingSet = [
          ""
          "CAP_NET_BIND_SERVICE"
        ];
      };
    };

    systemd.services.dn42-recursor-healthcheck = {
      description = "Anycast healthcheck for DN42 recursive DNS";
      wantedBy = [
        "multi-user.target"
        "unbound.service"
      ];
      bindsTo = [ "unbound.service" ];
      after = [
        "unbound.service"
        "systemd-networkd.service"
        "bird.service"
      ];
      serviceConfig = {
        DynamicUser = true;
        AmbientCapabilities = [
          ""
          "CAP_NET_ADMIN"
        ];
        CapabilityBoundingSet = [
          ""
          "CAP_NET_ADMIN"
        ];
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
        ];
        ExecStart = lib.getExe healthcheckScript;
        ExecStopPost = lib.getExe withdrawAddrs;
        Restart = "always";
        RestartSec = "5s";
      };
    };

    networking.firewall.extraInputRules = ''
      iifname "wg-*" ip daddr ${cfg.ipv4} tcp dport ${toString dnsPort} accept
      iifname "wg-*" ip daddr ${cfg.ipv4} udp dport ${toString dnsPort} accept
      iifname "wg-*" ip6 daddr ${cfg.ipv6} tcp dport ${toString dnsPort} accept
      iifname "wg-*" ip6 daddr ${cfg.ipv6} udp dport ${toString dnsPort} accept
    '';

    my.services.dn42.mesh.extraInputRules = ''
      ip daddr ${cfg.ipv4} tcp dport ${toString dnsPort} accept
      ip daddr ${cfg.ipv4} udp dport ${toString dnsPort} accept
      ip6 daddr ${cfg.ipv6} tcp dport ${toString dnsPort} accept
      ip6 daddr ${cfg.ipv6} udp dport ${toString dnsPort} accept
    '';

    my.networking = {
      usedTCPPorts = {
        dn42-recursor-probe = probePort;
      }
      // lib.optionalAttrs (!hasAuthoritativeDns) {
        dn42-recursor = dnsPort;
      };
      usedUDPPorts = {
        dn42-recursor-probe = probePort;
      }
      // lib.optionalAttrs (!hasAuthoritativeDns) {
        dn42-recursor = dnsPort;
      };
    };
  };
}
