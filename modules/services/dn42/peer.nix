{
  config,
  helpers,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  inherit (helpers.network) formatHostPort;
  cfg = config.my.services.dn42;
  dn42 = config.networking.dn42;
  peers = lib.attrValues cfg.peers;
  throttledPeers = lib.filterAttrs (
    _: peer: peer.bandwidth != null && !peer.throttleExempt
  ) cfg.peers;
  throttleCfg = cfg.peerThrottle;
  throttleActive = throttleCfg.enable && throttledPeers != { };
  toTcBandwidth = bw: if lib.hasSuffix "bit" bw then bw else "${bw}bit";
  bandwidthToBytesPerSec =
    bw:
    let
      m = builtins.match "^([0-9]+)([KMG])?(bit)?$" bw;
      n = lib.toInt (builtins.elemAt m 0);
      unit = builtins.elemAt m 1;
      mult =
        if unit == "K" then
          1000
        else if unit == "M" then
          1000000
        else if unit == "G" then
          1000000000
        else
          1;
    in
    assert lib.assertMsg (m != null) "Invalid bandwidth specification: ${bw}";
    (n * mult) / 8;
  throttledBytesPerSec = bandwidthToBytesPerSec throttleCfg.throttledBandwidth;
  peerTable = pkgs.writeText "dn42-peer-throttle-peers.tsv" (
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: peer: "${peer.interface}\t${name}\t${toTcBandwidth peer.bandwidth}"
      ) throttledPeers
    )
    + "\n"
  );
  throttleScript = pkgs.writeShellApplication {
    name = "dn42-peer-throttle";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.iproute2
      pkgs.nftables
    ];
    text = ''
      state_dir="/run/dn42-peer-throttle"
      window_seconds=${toString (throttleCfg.windowHours * 3600)}
      limit_bytes=${toString (throttleCfg.limitGiB * 1073741824)}
      recover_bytes=${toString (throttleCfg.recoverGiB * 1073741824)}
      throttled_tc=${lib.escapeShellArg (toTcBandwidth throttleCfg.throttledBandwidth)}

      now=$(date +%s)
      cutoff=$((now - window_seconds))

      while IFS=$'\t' read -r iface peer normal_tc; do
        rx_file="/sys/class/net/$iface/statistics/rx_bytes"
        tx_file="/sys/class/net/$iface/statistics/tx_bytes"
        [ -r "$rx_file" ] && [ -r "$tx_file" ] || continue

        read -r rx < "$rx_file"
        read -r tx < "$tx_file"
        cur=$((rx + tx))

        hist="$state_dir/$iface.tsv"
        tmp="$hist.tmp"
        flag="$state_dir/$iface.throttled"
        [ -f "$hist" ] || : > "$hist"

        total=$(awk -v now="$now" -v cur="$cur" -v cutoff="$cutoff" -v out="$tmp" '
          $1 >= cutoff {
            print $1 "\t" $2 > out
            if (has_prev) {
              delta += ($2 >= prev) ? ($2 - prev) : $2
            }
            prev = $2
            has_prev = 1
          }
          END {
            print now "\t" cur > out
            if (has_prev) {
              delta += (cur >= prev) ? (cur - prev) : cur
            }
            printf "%.0f\n", delta + 0
          }
        ' "$hist")
        mv -f "$tmp" "$hist"

        was_throttled=0
        [ -e "$flag" ] && was_throttled=1

        if [ "$total" -ge "$limit_bytes" ]; then
          if [ "$was_throttled" -eq 0 ]; then
            touch "$flag"
            echo "throttled $iface ($peer): ''${total}B >= ''${limit_bytes}B -> $throttled_tc"
          fi
        elif [ "$total" -lt "$recover_bytes" ] && [ "$was_throttled" -eq 1 ]; then
          rm -f "$flag"
          echo "restored $iface ($peer): ''${total}B < ''${recover_bytes}B -> $normal_tc"
        fi

        if [ -e "$flag" ]; then
          qdisc=$(tc qdisc show dev "$iface")
          case "$qdisc" in
            *"qdisc cake "*"bandwidth $throttled_tc"*) ;;
            *"qdisc cake "*)
              tc qdisc change dev "$iface" root cake bandwidth "$throttled_tc"
              ;;
          esac
          nft add element inet dn42-peer-pps throttled_ifaces "{ \"$iface\" }"
        elif [ "$was_throttled" -eq 1 ]; then
          qdisc=$(tc qdisc show dev "$iface")
          case "$qdisc" in
            *"qdisc cake "*)
              tc qdisc change dev "$iface" root cake bandwidth "$normal_tc"
              ;;
          esac
          nft delete element inet dn42-peer-pps throttled_ifaces "{ \"$iface\" }" 2>/dev/null || true
        fi
      done < ${peerTable}
    '';
  };
  localNode = lib.findFirst (node: node.hostName == hostName) null (lib.attrValues cfg.mesh.nodes);
  lines = lib.concatStringsSep "\n";

  # Well-known, DN42 standard (64511:*), and AS4242420642 large community helpers.
  communityDefinitions = [
    "define OWN_ASN = ${toString dn42.asn};"
    "define COMM_GRACEFUL_SHUTDOWN = (65535, 0);"
    "define DN42_NODE_ID = ${toString localNode.id};"
    "define DN42_NODE_REGION = ${toString localNode.region};"
    "define DN42_NODE_COUNTRY = ${toString localNode.country};"
  ]
  ++ lib.optional cfg.flapDamping.enable "define COMM_FLAPPING = (64511, 65282);"
  ++ [
    ""
    ''
      function dn42_is_draining() -> bool {
        include "/run/bird/drain-*.conf";
        return false;
      }

      function dn42_update_crypto(int link_crypto) {
        bgp_community.add((64511, link_crypto));
        if (64511, 31) ~ bgp_community then bgp_community.delete([(64511, 32..36)]);
        else if (64511, 32) ~ bgp_community then bgp_community.delete([(64511, 33..36)]);
        else if (64511, 33) ~ bgp_community then bgp_community.delete([(64511, 34..36)]);
        else if (64511, 34) ~ bgp_community then bgp_community.delete([(64511, 35..36)]);
        else if (64511, 35) ~ bgp_community then bgp_community.delete((64511, 36));
      }

      function dn42_update_topology(int link_topology) {
        bgp_community.add((64511, link_topology));
        if (64511, 89) ~ bgp_community then bgp_community.delete([(64511, 81..88)]);
        else if (64511, 85) ~ bgp_community then bgp_community.delete([(64511, 81..84)]);
        else if (64511, 84) ~ bgp_community then bgp_community.delete([(64511, 81..83)]);
        else if (64511, 83) ~ bgp_community then bgp_community.delete([(64511, 81..82)]);
        else if (64511, 82) ~ bgp_community then bgp_community.delete((64511, 81));
      }
    ''
  ];

  importCommon = lines (
    [
      "function dn42_ebgp_import_common() {"
    ]
    ++ lib.optional cfg.flapDamping.enable "  bgp_community.delete(COMM_FLAPPING);"
    ++ [
      # Only the action functions (0, 101..103) survive from a neighbour.
      "  bgp_large_community.delete([(OWN_ASN, 1..100, *), (OWN_ASN, 104..0xffffffff, *)]);"
      "  dn42_update_crypto(34);"
      "  dn42_update_topology(83);"
      "  bgp_large_community.add((OWN_ASN, 10, DN42_NODE_ID));"
      "  bgp_large_community.add((OWN_ASN, 11, DN42_NODE_REGION));"
      "  bgp_large_community.add((OWN_ASN, 12, DN42_NODE_COUNTRY));"
      "  if COMM_GRACEFUL_SHUTDOWN ~ bgp_community then bgp_local_pref = 0;"
      "  if dn42_is_draining() then {"
      "    bgp_community.add(COMM_GRACEFUL_SHUTDOWN);"
      "    bgp_local_pref = 0;"
      "  }"
      "}"
    ]
  );

  mkImportFilter =
    {
      name,
      pool,
      roaTable,
      flapRoaTable,
    }:
    lines (
      [
        "filter ${name} {"
        "  if net ~ [ ${pool}+ ] then reject;"
        "  if roa_check(${roaTable}) != ROA_VALID then reject;"
        "  dn42_ebgp_import_common();"
      ]
      ++ lib.optionals cfg.flapDamping.enable [
        "  if roa_check(${flapRoaTable}, net, bgp_path.last) = ROA_INVALID then {"
        "    bgp_community.add(COMM_FLAPPING);"
        "    bgp_local_pref = 0;"
        "  }"
      ]
      ++ [
        "  accept;"
        "}"
      ]
    );

  exportFunction = lines (
    [
      "function dn42_ebgp_export(int peer_asn) -> bool"
      "{"
      "  if source = RTS_STATIC then {"
      "    bgp_community.add((64511, DN42_NODE_REGION));"
      "    bgp_community.add((64511, DN42_NODE_COUNTRY));"
      "    bgp_large_community.add((OWN_ASN, 10, DN42_NODE_ID));"
      "    bgp_large_community.add((OWN_ASN, 11, DN42_NODE_REGION));"
      "    bgp_large_community.add((OWN_ASN, 12, DN42_NODE_COUNTRY));"
      "    dn42_update_crypto(34);"
      "    dn42_update_topology(83);"
      "    if dn42_is_draining() then bgp_community.add(COMM_GRACEFUL_SHUTDOWN);"
      "    return true;"
      "  }"
      "  if source = RTS_BGP then {"
    ]
    ++ lib.optional cfg.flapDamping.enable "    if COMM_FLAPPING ~ bgp_community then return false;"
    ++ [
      "    if (OWN_ASN, 0, peer_asn) ~ bgp_large_community then return false;"
      "    if (OWN_ASN, 103, peer_asn) ~ bgp_large_community then {"
      "      bgp_path.prepend(OWN_ASN); bgp_path.prepend(OWN_ASN); bgp_path.prepend(OWN_ASN);"
      "    } else if (OWN_ASN, 102, peer_asn) ~ bgp_large_community then {"
      "      bgp_path.prepend(OWN_ASN); bgp_path.prepend(OWN_ASN);"
      "    } else if (OWN_ASN, 101, peer_asn) ~ bgp_large_community then bgp_path.prepend(OWN_ASN);"
      "    bgp_large_community.delete([(OWN_ASN, 0, *), (OWN_ASN, 101..103, *)]);"
      "    dn42_update_crypto(34);"
      "    dn42_update_topology(83);"
      "    if dn42_is_draining() then bgp_community.add(COMM_GRACEFUL_SHUTDOWN);"
      "    return true;"
      "  }"
      ""
      "  return false;"
      "}"
    ]
  );

  filterBlocks = [
    importCommon
    ""
    (mkImportFilter {
      name = "dn42_ebgp4_import";
      pool = dn42.ipv4.pool;
      roaTable = "dn42_roa4";
      flapRoaTable = "roa_flap_v4";
    })
    ""
    (mkImportFilter {
      name = "dn42_ebgp6_import";
      pool = dn42.ipv6.pool;
      roaTable = "dn42_roa6";
      flapRoaTable = "roa_flap_v6";
    })
    ""
    exportFunction
  ];
  birdFilters = lines (communityDefinitions ++ filterBlocks);

  # eBGP peers run over WireGuard, with the BGP session on IPv6 link-local
  # (multiprotocol / extended-next-hop). Relies on dn42.nix for the dn42_peer
  # bird template, services.bird, and the dn42_wg_private_key sops secret.
  mkNetdev =
    peer:
    lib.nameValuePair "20-${peer.interface}" {
      netdevConfig = {
        Name = peer.interface;
        Kind = "wireguard";
        MTUBytes = toString peer.mtu;
      };
      wireguardConfig = {
        ListenPort = peer.listenPort;
        PrivateKeyFile = peer.privateKeyFile;
        RouteTable = "off";
      };
      wireguardPeers = [
        (
          {
            PublicKey = peer.publicKey;
            AllowedIPs = [
              "0.0.0.0/0"
              "::/0"
            ];
            PersistentKeepalive = 25;
          }
          // lib.optionalAttrs (peer.endpoint != null) {
            Endpoint = formatHostPort peer.endpoint peer.peerPort;
          }
        )
      ];
    };

  mkNetwork =
    peer:
    lib.nameValuePair "20-${peer.interface}" (
      {
        matchConfig.Name = peer.interface;
        address = [ "${peer.localLinkLocal}/64" ];
        linkConfig.RequiredForOnline = "no";
        networkConfig = {
          IPv4ReversePathFilter = "no";
          IPv6AcceptRA = false;
          LinkLocalAddressing = "no";
        };
      }
      // lib.optionalAttrs (peer.bandwidth != null) {
        cakeConfig.Bandwidth = peer.bandwidth;
      }
    );

  mkBird = peer: ''
    protocol bgp dn42_${lib.replaceStrings [ "-" ] [ "_" ] peer.interface} from dn42_peer {
      enable extended messages on;
      enforce first as on;
      prefer older on;

      ipv4 {
        preference 200;
        next hop self ebgp;
        extended next hop on;
        import table on;
        import filter dn42_ebgp4_import;
        import limit 10000 action block;
        export where dn42_ebgp_export(${toString peer.asn});
        export table on;
      };
      ipv6 {
        preference 200;
        next hop self ebgp;
        import table on;
        import filter dn42_ebgp6_import;
        import limit 10000 action block;
        export where dn42_ebgp_export(${toString peer.asn});
        export table on;
      };
      neighbor ${peer.peerLinkLocal}%'${peer.interface}' as ${toString peer.asn};
    }
  '';
in
{
  options = {
    # What the Bird side of a peer is made of, for whatever else brings up
    # peers (the autopeer agent's runtime ones), so they cannot drift from
    # the declared ones.
    my.services.dn42.peerBird = lib.mkOption {
      internal = true;
      readOnly = true;
      type = lib.types.raw;
      default = {
        filters = birdFilters;
        protocol = mkBird;
      };
    };

    my.services.dn42.peers = lib.mkOption {
      default = { };
      description = ''
        External dn42 eBGP peers (other ASes), each over its own WireGuard tunnel.
        Port convention "2 + last 4 of peer ASN":
          - peerPort   = 2 + our ASN last 4 (we dial this)
          - listenPort = 2 + their ASN last 4 (they dial this)
      '';
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              interface = lib.mkOption {
                type = lib.types.str;
                default = "wg-${name}";
                description = "WireGuard interface name.";
              };
              asn = lib.mkOption {
                type = lib.types.ints.u32;
                description = "Peer ASN.";
              };
              listenPort = lib.mkOption {
                type = lib.types.port;
                description = "Our WireGuard listen port (the peer dials this).";
              };
              endpoint = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = "Peer WireGuard endpoint host (without port).";
              };
              peerPort = lib.mkOption {
                type = lib.types.nullOr lib.types.port;
                default = null;
                description = "Peer WireGuard port (we dial this).";
              };
              publicKey = lib.mkOption {
                type = lib.types.str;
                description = "Peer WireGuard public key.";
              };
              peerLinkLocal = lib.mkOption {
                type = lib.types.str;
                description = "Peer IPv6 link-local address for the BGP session.";
              };
              localLinkLocal = lib.mkOption {
                type = lib.types.str;
                default = "fe80::642";
                description = "Our IPv6 link-local on the peering interface (ASN-derived).";
              };
              mtu = lib.mkOption {
                type = lib.types.ints.positive;
                default = 1420;
                description = "Tunnel MTU.";
              };
              bandwidth = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = "100M";
                description = "Egress CAKE bandwidth cap in bits/s (systemd.network Bandwidth= syntax); null disables shaping.";
              };
              throttleExempt = lib.mkOption {
                type = lib.types.bool;
                default = false;
                description = "Exempt this peer from automatic rolling-window bandwidth throttling.";
              };
              privateKeyFile = lib.mkOption {
                type = lib.types.path;
                default = config.secretspec.secrets.dn42_wg_private_key.path;
                defaultText = lib.literalExpression "config.secretspec.secrets.dn42_wg_private_key.path";
                description = "WireGuard private key file.";
              };
            };
          }
        )
      );
    };
    my.services.dn42.peerThrottle = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Automatically throttle eBGP peers to a lower CAKE cap when rolling transfer exceeds limitGiB.";
      };
      windowHours = lib.mkOption {
        type = lib.types.ints.positive;
        default = 24;
        description = "Rolling window length in hours.";
      };
      limitGiB = lib.mkOption {
        type = lib.types.ints.positive;
        default = 30;
        description = "Per-interface RX+TX transfer in GiB over windowHours that triggers throttling.";
      };
      recoverGiB = lib.mkOption {
        type = lib.types.ints.positive;
        default = 20;
        description = "Per-interface RX+TX transfer in GiB below which the normal CAKE bandwidth is restored.";
      };
      throttledBandwidth = lib.mkOption {
        type = lib.types.str;
        default = "1M";
        description = "CAKE egress bandwidth cap while throttled (bits/s, e.g. 1M).";
      };
    };
  };

  config = lib.mkIf (cfg.peers != { }) {
    assertions = lib.optional throttleActive {
      assertion = throttleCfg.recoverGiB < throttleCfg.limitGiB;
      message = "my.services.dn42.peerThrottle.recoverGiB must be less than limitGiB.";
    };
    boot.kernelModules = lib.optional (lib.any (peer: peer.bandwidth != null) peers) "sch_cake";
    networking.firewall.allowedUDPPorts = map (peer: peer.listenPort) peers;

    my.networking = {
      usedTCPPorts.bird-bgp = 179;
      usedUDPPorts = lib.listToAttrs (
        map (peer: lib.nameValuePair "dn42-peer/${peer.interface}" peer.listenPort) peers
      );
    };

    # eBGP runs over TCP/179 inside the WireGuard tunnel; allow it per peer
    # interface only (not the whole host).
    networking.firewall.interfaces = lib.listToAttrs (
      map (peer: lib.nameValuePair peer.interface { allowedTCPPorts = [ 179 ]; }) peers
    );

    # Cap forwarded packet rates per eBGP interface (and forwarded ingress byte
    # rate when a peer is throttled). Runs in forward hook after dn42-forward,
    # skipping local BGP TCP/179 and never touching internal mesh links.
    networking.nftables.tables.dn42-peer-pps = {
      family = "inet";
      content = ''
        set ebgp_ifaces {
          type ifname
          elements = { ${lib.concatMapStringsSep ", " (peer: ''"${peer.interface}"'') peers} }
        }
        set throttled_ifaces {
          type ifname
        }
        set small_pps {
          type ifname
          size 256
          flags dynamic, timeout
          timeout 1m
        }
        set all_pps {
          type ifname
          size 256
          flags dynamic, timeout
          timeout 1m
        }
        set rx_throttle {
          type ifname
          size 256
          flags dynamic, timeout
          timeout 1m
        }

        chain forward {
          type filter hook forward priority filter + 1; policy accept;
          iifname @ebgp_ifaces meta length < 300 update @small_pps { iifname limit rate over 5000/second burst 10000 packets } drop
          iifname @ebgp_ifaces update @all_pps { iifname limit rate over 12000/second burst 24000 packets } drop
          iifname @throttled_ifaces update @rx_throttle { iifname limit rate over ${toString throttledBytesPerSec} bytes/second burst ${
            toString (throttledBytesPerSec * 2)
          } bytes } drop
        }
      '';
    };

    services.bird.config = lib.mkAfter (
      lib.concatStringsSep "\n" ([ birdFilters ] ++ map mkBird peers)
    );

    systemd.network.netdevs = lib.listToAttrs (map mkNetdev peers);
    systemd.network.networks = lib.listToAttrs (map mkNetwork peers);

    my.systemd.harden = lib.optional throttleActive "dn42-peer-throttle";
    systemd.services.dn42-peer-throttle = lib.mkIf throttleActive {
      description = "Enforce rolling-window CAKE bandwidth throttle for DN42 eBGP peers";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe throttleScript;
        PrivateUsers = false;
        AmbientCapabilities = [
          ""
          "CAP_NET_ADMIN"
        ];
        CapabilityBoundingSet = [
          ""
          "CAP_NET_ADMIN"
        ];
        RestrictAddressFamilies = [ "AF_NETLINK" ];
        RuntimeDirectory = "dn42-peer-throttle";
        RuntimeDirectoryPreserve = "yes";
      };
    };
    systemd.timers.dn42-peer-throttle = lib.mkIf throttleActive {
      description = "Periodic DN42 eBGP peer transfer check";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "2m";
        OnUnitActiveSec = "1m";
        AccuracySec = "10s";
      };
    };
  };
}
