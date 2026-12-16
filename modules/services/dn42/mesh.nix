{
  config,
  helpers,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) allUnique;
  inherit (helpers.network) formatHostPort;
  cfg = config.my.services.dn42.mesh;
  nodes = cfg.nodes;
  links = cfg.links;
  nodeNames = builtins.attrNames nodes;
  localNodeName = lib.findFirst (name: nodes.${name}.hostName == hostName) null nodeNames;
  linkNodes = link: lib.splitString "-" (lib.removePrefix "wg-" link.name);
  enabled = cfg.enable && localNodeName != null;
  localLinks = lib.filter (link: builtins.elem localNodeName (linkNodes link)) links;
  ibgpPeers = lib.filterAttrs (name: _: name != localNodeName) nodes;
  dn42KernelRoutingTable = 642;
  mainRoutingTable = 254;
  dn42RoutingPolicyRules = [
    # Keep the management mesh out of the DN42 full-table lookup.
    {
      Priority = 9000;
      To = "10.203.0.0/24";
      Table = mainRoutingTable;
    }
    {
      Priority = 9001;
      To = "fd42:203::/64";
      Table = mainRoutingTable;
    }
    {
      Priority = 10000;
      To = "10.0.0.0/8";
      Table = dn42KernelRoutingTable;
    }
    {
      Priority = 10001;
      To = "172.20.0.0/14";
      Table = dn42KernelRoutingTable;
    }
    {
      Priority = 10002;
      To = "172.31.0.0/16";
      Table = dn42KernelRoutingTable;
    }
    {
      Priority = 10003;
      To = "fd00::/8";
      Table = dn42KernelRoutingTable;
    }
    # An address in DN42 that DN42 has no route to is unreachable. Without
    # these the lookup goes on to main and takes its default route: packets
    # for DN42, forwarded ones and the looking glass's probes alike, would
    # leave through the provider. Main is still asked, without its default
    # route, for what is connected there, like a mesh link.
    {
      Priority = 10010;
      To = "172.20.0.0/14";
      Table = mainRoutingTable;
      SuppressPrefixLength = 0;
    }
    {
      Priority = 10011;
      To = "fd00::/8";
      Table = mainRoutingTable;
      SuppressPrefixLength = 0;
    }
    {
      Priority = 10020;
      To = "172.20.0.0/14";
      Type = "unreachable";
    }
    {
      Priority = 10021;
      To = "fd00::/8";
      Type = "unreachable";
    }
  ];

  assertions =
    let
      nodeList = builtins.attrValues nodes;
      nodeIds = map (node: node.id) nodeList;
      nodeRegions = map (node: node.region) nodeList;
      nodeCountries = map (node: node.country) nodeList;
      nodeHostNames = map (node: node.hostName) nodeList;
      nodeIPv4s = map (node: node.ipv4) nodeList;
      nodeIPv6s = map (node: node.ipv6) nodeList;
      linkNodeNames = lib.concatMap linkNodes links;
      linkNames = map (link: link.name) links;
      ports = map (link: link.port) links;
      v4s = lib.concatMap (link: [
        link.a4
        link.b4
      ]) links;
      v6s = lib.concatMap (link: [
        link.a6
        link.b6
      ]) links;
      lls = lib.concatMap (link: [
        link.aLinkLocal
        link.bLinkLocal
      ]) links;
    in
    [
      {
        assertion = allUnique nodeIds && lib.all (id: id > 0) nodeIds;
        message = "dn42 mesh node ids must be unique positive integers.";
      }
      {
        assertion = lib.all (region: region >= 41 && region <= 70) nodeRegions;
        message = "dn42 mesh node regions must be in the DN42 region community range 41..70.";
      }
      {
        assertion = lib.all (country: country >= 1000 && country <= 1999) nodeCountries;
        message = "dn42 mesh node countries must be in the DN42 country community range 1000..1999.";
      }
      {
        assertion = allUnique nodeHostNames;
        message = "dn42 mesh node host names must be unique.";
      }
      {
        assertion = lib.all (name: builtins.hasAttr name nodes) linkNodeNames;
        message = "dn42 mesh links must reference existing node names.";
      }
      {
        assertion = allUnique nodeIPv4s;
        message = "dn42 mesh node IPv4 addresses must be unique.";
      }
      {
        assertion = allUnique nodeIPv6s;
        message = "dn42 mesh node IPv6 addresses must be unique.";
      }
      {
        assertion = allUnique linkNames;
        message = "dn42 mesh link names must be unique.";
      }
      {
        assertion = allUnique ports;
        message = "dn42 mesh WireGuard listen ports must be unique.";
      }
      {
        assertion = allUnique v4s;
        message = "dn42 mesh IPv4 addresses must be unique.";
      }
      {
        assertion = allUnique v6s;
        message = "dn42 mesh IPv6 addresses must be unique.";
      }
      {
        assertion = allUnique lls;
        message = "dn42 mesh link-local addresses must be unique.";
      }
      {
        assertion = lib.all (link: (link.cost or 0) >= 1 && (link.cost or 0) <= 65535) links;
        message = "dn42 mesh links must specify an integer OSPF cost in 1..65535.";
      }
      {
        assertion = lib.all (
          link:
          !(link ? ipVersion)
          || builtins.elem link.ipVersion [
            4
            6
          ]
        ) links;
        message = "dn42 mesh link ipVersion must be 4 or 6 when set.";
      }
    ];

  linkSide =
    link:
    let
      endpoints = linkNodes link;
      a = builtins.elemAt endpoints 0;
      b = builtins.elemAt endpoints 1;
    in
    if a == localNodeName then
      {
        local4 = link.a4;
        local6 = link.a6;
        localLinkLocal = link.aLinkLocal;
        peer = nodes.${b};
      }
    else
      {
        local4 = link.b4;
        local6 = link.b6;
        localLinkLocal = link.bLinkLocal;
        peer = nodes.${a};
      };

  mkNetdev =
    link:
    let
      side = linkSide link;
      endpointHost =
        if link ? ipVersion then
          "v${toString link.ipVersion}.${side.peer.endpoint}"
        else
          side.peer.endpoint;
    in
    lib.nameValuePair "20-${link.name}" {
      netdevConfig = {
        Name = link.name;
        Kind = "wireguard";
        MTUBytes = "1280";
      };
      wireguardConfig = {
        ListenPort = link.port;
        PrivateKeyFile = config.secretspec.secrets.dn42_wg_private_key.path;
      };
      wireguardPeers = [
        (
          {
            PublicKey = side.peer.publicKey;
            AllowedIPs = [
              "0.0.0.0/0"
              "::/0"
            ];
          }
          // lib.optionalAttrs (!(side.peer.passive or false)) {
            Endpoint = formatHostPort endpointHost link.port;
            PersistentKeepalive = 25;
          }
        )
      ];
    };

  mkNetwork =
    link:
    let
      side = linkSide link;
    in
    lib.nameValuePair "20-${link.name}" {
      matchConfig.Name = link.name;
      address = [
        "${side.local4}/31"
        "${side.localLinkLocal}/64"
        "${side.local6}/127"
      ];
      linkConfig.RequiredForOnline = "no";
      networkConfig = {
        IPv4ReversePathFilter = "no";
        IPv6AcceptRA = false;
        LinkLocalAddressing = "no";
      };
    };
in
{
  options.my.services.dn42.authoritativeDns = {
    tsigKeyName = lib.mkOption {
      type = lib.types.str;
      default = "hostdzire-sfo-noboard-xfr";
      description = "Shared TSIG key name for DN42 authoritative zone transfers.";
    };

    tsigKeyAlgorithm = lib.mkOption {
      type = lib.types.enum [ "hmac-sha256" ];
      default = "hmac-sha256";
      description = "TSIG algorithm for DN42 authoritative zone transfers.";
    };
  };

  options.my.services.dn42.mesh = {
    enable = lib.mkEnableOption "DN42 internal mesh";

    nodes = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      description = "Internal DN42 mesh nodes keyed by short node name.";
    };

    links = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      description = "Internal DN42 mesh WireGuard links.";
    };

    asn = lib.mkOption {
      type = lib.types.ints.u32;
      description = "Local DN42 ASN.";
    };

    ipv4Pool = lib.mkOption {
      type = lib.types.str;
      description = "Local DN42 IPv4 pool.";
    };

    ipv6Pool = lib.mkOption {
      type = lib.types.str;
      description = "Local DN42 IPv6 pool.";
    };

    roaRegistry = lib.mkOption {
      type = lib.types.path;
      description = "DN42 registry source for ROA generation.";
    };

    flapDamping.serverAddress = lib.mkOption {
      type = lib.types.str;
      description = "Central FlapAlerted address.";
    };

    extraInputRules = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Extra nftables rules allowed in the wg-* input allowlist chain.";
    };
  };

  config = lib.mkIf enabled (
    let
      node = nodes.${localNodeName};
      localMeshIfaces = lib.concatMapStringsSep ", " (link: ''"${link.name}"'') localLinks;
      bfdInterfaces = map (link: link.name) (lib.filter (link: link.bfd or true) localLinks);
      bfdInterfaceList = lib.concatMapStringsSep ", " builtins.toJSON bfdInterfaces;
      gracefulShutdownScript = pkgs.writeShellApplication {
        name = "dn42-graceful-shutdown";
        runtimeInputs = [
          pkgs.bird2
          pkgs.coreutils
        ];
        text = ''
          drain_file="/run/bird/drain-active.conf"
          trap 'rm -f "$drain_file"' EXIT

          [[ -S /run/bird/bird.ctl ]] || exit 0
          printf 'return true;\n' > "$drain_file"
          birdc configure soft || true
          sleep 2
          birdc disable '"dn42_wg_*"' '"Node rebooting"' || true
          birdc disable '"dn42_ibgp_*"' '"Node rebooting"' || true
          sleep 1
        '';
      };
    in
    {
      inherit assertions;

      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = 1;
        "net.ipv6.conf.all.forwarding" = 1;
        "net.ipv4.conf.all.rp_filter" = lib.mkForce 0;
        "net.ipv4.conf.default.rp_filter" = lib.mkForce 0;
      };

      networking.nftables.tables.dn42-forward = {
        family = "inet";
        content = ''
          chain prerouting {
            type filter hook prerouting priority raw; policy accept;
            iifname "wg-*" jump wg-antispoof
            iifname != "lo" iifname != "wg-*" jump non-wg-antispoof
            iifname "wg-*" fib daddr type != { local, broadcast, multicast } notrack
          }
          chain wg-antispoof {
            ip saddr 10.203.0.0/24 drop
            ip6 saddr fd42:203::/64 drop
            ${lib.optionalString (localLinks != [ ]) ''
              iifname { ${localMeshIfaces} } ip saddr 192.168.242.0/24 return
            ''}
            ip saddr != { 10.0.0.0/8, 172.20.0.0/14, 172.31.0.0/16 } drop
            ip6 saddr != { fd00::/8, fe80::/10 } drop
          }
          chain non-wg-antispoof {
            ip saddr { 172.20.0.0/14, 172.31.0.0/16 } jump non-wg-drop
            ip daddr { 172.20.0.0/14, 172.31.0.0/16 } jump non-wg-drop
            ip6 saddr != fd42:203::/64 ip6 saddr fd00::/8 jump non-wg-drop
            ip6 daddr != fd42:203::/64 ip6 daddr fd00::/8 jump non-wg-drop
          }
          chain non-wg-drop {
            iifname "ranet-*" limit rate 5/minute burst 10 packets log prefix "ranet-tripwire kind=fwd: "
            drop
          }
          chain input {
            type filter hook input priority filter; policy accept;
            iifname "wg-*" jump wg-input
          }
          chain wg-input {
            ct state established,related accept
            ip protocol icmp accept
            ip6 nexthdr ipv6-icmp accept
            ${lib.optionalString (localLinks != [ ]) ''
              iifname { ${localMeshIfaces} } meta l4proto 89 accept
            ''}
            ${lib.optionalString (bfdInterfaces != [ ]) ''
              iifname { ${bfdInterfaceList} } udp dport 3784 accept
            ''}
            tcp dport 179 accept
            ${cfg.extraInputRules}
            drop
          }
          chain output {
            type filter hook output priority filter; policy accept;
            oifname "lo" accept
            oifname "wg-*" accept
            ip saddr { 172.20.0.0/14, 172.31.0.0/16 } drop
            ip6 saddr != fd42:203::/64 ip6 saddr fd00::/8 drop
          }
          chain forward-mangle {
            type filter hook forward priority mangle; policy accept;
            iifname "wg-*" oifname "wg-*" tcp flags syn / syn,rst tcp option maxseg size set rt mtu
          }
          chain forward {
            type filter hook forward priority filter; policy accept;
            iifname "wg-*" oifname != "wg-*" drop
            iifname != "wg-*" oifname "wg-*" drop
          }
        '';
      };

      secretspec = {
        enable = true;
        secrets.dn42_wg_private_key = {
          description = "DN42 WireGuard private key";
          providers = [ "sops-host" ];
          owner = "systemd-network";
          mode = "0400";
          restartUnits = [ "systemd-networkd.service" ];
        };
      };

      my.services.dn42.flapDamping = {
        enable = true;
        runServer = lib.mkDefault false;
        serverAddress = cfg.flapDamping.serverAddress;
      };

      networking.firewall = {
        allowedUDPPorts = map (link: link.port) localLinks;
        checkReversePath = false;
        interfaces = lib.listToAttrs (
          map (
            link:
            lib.nameValuePair link.name {
              allowedTCPPorts = [ 179 ];
              allowedUDPPorts = lib.optional (lib.elem link.name bfdInterfaces) 3784;
            }
          ) localLinks
        );
      };

      my.networking = {
        usedTCPPorts = {
          bird-bgp = 179;
        };
        usedUDPPorts =
          lib.listToAttrs (map (link: lib.nameValuePair "dn42-mesh/${link.name}" link.port) localLinks)
          // lib.optionalAttrs (bfdInterfaces != [ ]) { bird-bfd = 3784; };
      };

      networking.dn42 = {
        enable = true;
        asn = cfg.asn;

        ipv4 = {
          address = node.ipv4;
          pool = cfg.ipv4Pool;
        };

        ipv6 = {
          address = node.ipv6;
          pool = cfg.ipv6Pool;
        };

        roa = {
          enable = true;
          registry = cfg.roaRegistry;
        };

        kernel.routingTable = dn42KernelRoutingTable;

        ospf = {
          enable = true;
          interfaces = lib.listToAttrs (
            map (
              link:
              lib.nameValuePair link.name {
                openFirewall = true;
                inherit (link) cost;
                bfd = lib.elem link.name bfdInterfaces;
              }
            ) localLinks
          );
        };

        ibgp = {
          enable = true;
          peers = lib.mapAttrs (_: peer: { address = peer.ipv6; }) ibgpPeers;
        };
      };

      services.bird = {
        enable = true;
        package = pkgs.bird2;
        autoReload = true;
        preCheckConfig = ''
          mkdir -p bird-drain-check
          sed -i "s|/run/bird/drain-|$PWD/bird-drain-check/drain-|" bird.conf
        '';
        config = lib.mkAfter ''
          ${lib.optionalString (bfdInterfaces != [ ]) ''
            protocol bfd dn42_bfd {
              accept direct;
              interface ${bfdInterfaceList} {
                interval 1 s;
                multiplier 3;
              };
            }
          ''}
          protocol direct dn42_direct_v4 {
            ipv4;
            interface "dn42-dummy";
          }
        '';
      };

      my.systemd.harden = [ "bird" ];
      systemd.services.bird.serviceConfig.RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
        "AF_NETLINK"
      ];

      systemd.services.dn42-graceful-shutdown = {
        description = "DN42 graceful BGP shutdown (RFC 8326 + RFC 9003) on host shutdown";
        wantedBy = [ "multi-user.target" ];
        after = [
          "bird.service"
          "systemd-networkd.service"
        ];
        restartIfChanged = false;
        stopIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = "bird";
          Group = "bird";
          TimeoutStopSec = 15;
          ExecStart = "${pkgs.coreutils}/bin/true";
          ExecStop = lib.getExe gracefulShutdownScript;
        };
      };

      systemd.services.frr.enable = lib.mkForce false;

      security.pki.certificateFiles = [
        "${pkgs.dn42-cacert}/etc/ssl/certs/dn42-ca.crt"
      ];

      systemd.network.netdevs = lib.listToAttrs (map mkNetdev localLinks);
      systemd.network.networks = (lib.listToAttrs (map mkNetwork localLinks)) // {
        "10-dn42-dummy" = {
          routingPolicyRules = dn42RoutingPolicyRules;
          # Being routed into DN42 does not make its names resolve: .dn42
          # exists only on DN42's own recursive resolvers, so those names go
          # there and every other name stays with the host's resolvers.
          dns = [
            "172.20.0.53"
            "fd42:d42:d42:54::1"
            "172.23.0.53"
            "fd42:d42:d42:53::1"
          ];
          domains = [ "~dn42" ];
          networkConfig = {
            DNSDefaultRoute = false;
            DNSSEC = false;
          };
        };
      };

    }
  );
}
