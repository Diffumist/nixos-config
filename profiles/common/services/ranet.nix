{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.ranet;
  port = 13000;
  babelPort = 6696;
  # ESP-in-UDP over a 1500-byte underlay; lower it if a provider path is tighter.
  mtu = 1400;
  dummy = "ranet";
  linkPrefix = "ranet-";
  birdSocket = "/run/bird-ranet/bird.ctl";

  active = lib.filterAttrs (_: node: node.publicKey != null) cfg.nodes;
  enabled = active ? ${hostName};
  local = active.${hostName};
  sshPorts = lib.optionals config.services.openssh.enable config.services.openssh.ports;

  # Unique IPv6 link-local derived from the node's unique management IPv4
  # (e.g. 10.203.0.2 -> fe80::10:203:0:2) so peers on an XFRM link never
  # collide and neighbors stay readable in birdc output.
  localLinkLocal = "fe80::${lib.replaceStrings [ "." ] [ ":" ] local.ipv4}";

  endpoints =
    node:
    [
      {
        serial_number = "0";
        address_family = "ip4";
        address = node.endpoint;
        inherit port;
      }
    ]
    ++ lib.optional node.dualStack {
      serial_number = "1";
      address_family = "ip6";
      address = node.endpoint;
      inherit port;
    };

  json = pkgs.formats.json { };
  registry = json.generate "ranet-registry.json" (
    lib.mapAttrsToList (name: node: {
      organization = name;
      public_key = "-----BEGIN PUBLIC KEY-----\n${node.publicKey}\n-----END PUBLIC KEY-----\n";
      nodes = [
        {
          common_name = name;
          endpoints = endpoints node;
        }
      ];
    }) active
  );
  ranetConfig = json.generate "ranet-config.json" {
    organization = hostName;
    common_name = hostName;
    endpoints = map (
      endpoint:
      endpoint
      // {
        address = null;
        updown = lib.getExe updown;
        fwmark = null;
      }
    ) (endpoints local);
  };

  # XFRM links only carry IPv6 link-local addresses; bird-ranet runs Babel-RTT
  # over them (with extended next hop for IPv4) and owns the host routes.
  updown = pkgs.writeShellApplication {
    name = "ranet-updown";
    runtimeInputs = [ pkgs.iproute2 ];
    text = ''
      case "$PLUTO_VERB" in
        up-*) ;;
        *) exit 0 ;;
      esac

      # Links are never deleted on down: a replaced SA can report down after
      # its successor reported up, and deleting then would blackhole a live
      # tunnel. Without a live SA Babel times out the neighbor and routes
      # around it through surviving mesh peers.
      link=${linkPrefix}$(printf '%08x' "$PLUTO_IF_ID_OUT")
      ip link add "$link" type xfrm if_id "$PLUTO_IF_ID_OUT" 2>/dev/null || true
      # Set addrgenmode in a separate netlink message before UP so the kernel
      # does not auto-generate a random link-local ahead of localLinkLocal.
      ip link set "$link" addrgenmode none
      ip link set "$link" mtu ${toString mtu} multicast on up
      ip -6 addr replace "${localLinkLocal}/64" dev "$link" nodad
    '';
  };

  # Ensure existing XFRM links (for example during live upgrade from static
  # updown routes) have multicast, link-local, and no stale boot-proto routes.
  birdPrepare = pkgs.writeShellApplication {
    name = "bird-ranet-prepare";
    runtimeInputs = [
      pkgs.gawk
      pkgs.iproute2
    ];
    text = ''
      while IFS= read -r link; do
        [ -n "$link" ] || continue
        ip link set "$link" mtu ${toString mtu} multicast on addrgenmode none up
        ip -6 addr replace "${localLinkLocal}/64" dev "$link" nodad
        while IFS= read -r addr; do
          [ -n "$addr" ] && [ "$addr" != "${localLinkLocal}/64" ] || continue
          ip -6 addr del "$addr" dev "$link" || true
        done < <(ip -o -6 addr show dev "$link" scope link | awk '{ print $4 }')
        ip route flush dev "$link" proto boot || true
        ip -6 route flush dev "$link" proto boot || true
      done < <(ip -o link show type xfrm | awk -F': ' '$2 ~ /^${linkPrefix}/ { split($2, a, "@"); print a[1] }')
    '';
  };

  birdConfig = pkgs.runCommand "bird-ranet.conf" { } ''
    cat > "$out" <<'EOF'
    router id ${local.ipv4};

    protocol device {
      scan time 10;
    }

    protocol direct ranet_direct {
      ipv4;
      ipv6;
      interface "${dummy}";
    }

    protocol babel ranet_babel {
      ipv4 {
        import where net ~ [ 10.203.0.0/24{32,32} ];
        export where net ~ [ 10.203.0.0/24{32,32} ];
      };
      ipv6 {
        import where net ~ [ fd42:203::/64{128,128} ];
        export where net ~ [ fd42:203::/64{128,128} ];
      };
      interface "${linkPrefix}*" {
        type tunnel;
        extended next hop on;
        # ~2 metric per ms across 10..500 ms; with tunnel rxcost 96, transit
        # must beat direct by ~50 ms (or replace a dead link) to win.
        rtt cost 980;
        rtt min 10 ms;
        rtt max 500 ms;
        rtt decay 42;
        hello interval 4 s;
        update interval 16 s;
      };
    }

    protocol kernel ranet_kernel_v4 {
      learn off;
      persist off;
      scan time 20;
      ipv4 {
        import none;
        export filter {
          if proto = "ranet_babel" && net ~ [ 10.203.0.0/24{32,32} ] then {
            krt_prefsrc = ${local.ipv4};
            accept;
          }
          reject;
        };
      };
    }

    protocol kernel ranet_kernel_v6 {
      learn off;
      persist off;
      scan time 20;
      ipv6 {
        import none;
        export filter {
          if proto = "ranet_babel" && net ~ [ fd42:203::/64{128,128} ] then {
            krt_prefsrc = ${local.ipv6};
            accept;
          }
          reject;
        };
      };
    }
    EOF
    ${pkgs.bird2}/bin/bird -p -c "$out"
  '';

  ranet = lib.escapeShellArgs [
    (lib.getExe pkgs.ranet)
    "--config=/etc/ranet/config.json"
    "--registry=/etc/ranet/registry.json"
    "--key=${
      if cfg.privateKeyFile != null then
        cfg.privateKeyFile
      else
        config.secretspec.secrets.ranet_private_key.path
    }"
  ];
in
{
  options.my.services.ranet = {
    nodes = lib.mkOption {
      description = ''
        Management mesh members keyed by host name. A node without a public
        key only reserves its addresses; setting the key enrolls the host.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            endpoint = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              description = "Public host name or address; null for a node that only dials out.";
            };
            dualStack = lib.mkEnableOption "an additional IPsec connection via the endpoint’s AAAA record";
            ipv4 = lib.mkOption {
              type = lib.types.str;
              description = "Management IPv4 address.";
            };
            ipv6 = lib.mkOption {
              type = lib.types.str;
              description = "Management IPv6 address.";
            };
            publicKey = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Base64 body of the node's Ed25519 public key PEM.";
            };
          };
        }
      );
      default =
        let
          baseurl = "diffumist.me";
        in
        {
          noboard-tyo = {
            dualStack = true;
            endpoint = "tyo-0.${baseurl}";
            ipv4 = "10.203.0.2";
            ipv6 = "fd42:203::2";
            publicKey = "MCowBQYDK2VwAyEAxaxg3eSL5D7leJWSY3wTVCfBuGZHNXRA7I8iqTCJQfY=";
          };
          wawo-hkg = {
            dualStack = true;
            endpoint = "hkg-0.${baseurl}";
            ipv4 = "10.203.0.3";
            ipv6 = "fd42:203::3";
            publicKey = "MCowBQYDK2VwAyEA5W61PykXaGk/o6hkTbFhO/kGeu+Vyj9Rnx+i2IkUw5E=";
          };
          vpstown-hkg = {
            dualStack = true;
            endpoint = "hkg-1.${baseurl}";
            ipv4 = "10.203.0.4";
            ipv6 = "fd42:203::4";
            publicKey = "MCowBQYDK2VwAyEAb36LDpzA0a54vXQwpmP4RdDG0GJMV5Xw2KZbuPZC+Rg=";
          };
          liteserver-ams = {
            dualStack = true;
            endpoint = "ams-0.${baseurl}";
            ipv4 = "10.203.0.11";
            ipv6 = "fd42:203::11";
            publicKey = "MCowBQYDK2VwAyEAHWD6/iFFNulDjkJ+RnYtdpc5XuuQNg0h83ETEjxuR/I=";
          };
          netcup-nue = {
            dualStack = true;
            endpoint = "nue-0.${baseurl}";
            ipv4 = "10.203.0.12";
            ipv6 = "fd42:203::12";
            publicKey = "MCowBQYDK2VwAyEANQX80uFK9lpujZVGJumGx5MoqGOfrpjPynBGXuVnhHY=";
          };
          rabisu-tur = {
            endpoint = "tur-0.${baseurl}";
            ipv4 = "10.203.0.13";
            ipv6 = "fd42:203::13";
            publicKey = "MCowBQYDK2VwAyEAoCrm/HrKymXZ06qH1UY6TsNqVQ8TASnM+LJ/jqtNBJM=";
          };
          berohost-fra = {
            dualStack = true;
            endpoint = "fra-0.${baseurl}";
            ipv4 = "10.203.0.14";
            ipv6 = "fd42:203::14";
            publicKey = "MCowBQYDK2VwAyEAC3CxSsu3k0hGgEpBr1IHNzX0rMWipXd34C72ZkxQgYk=";
          };
          dedirock-lax = {
            dualStack = true;
            endpoint = "lax-0.${baseurl}";
            ipv4 = "10.203.0.21";
            ipv6 = "fd42:203::21";
            publicKey = "MCowBQYDK2VwAyEA7HDRa9C8RhgvI+G4l+s4pAPaezQezPskA9e0DTIlCZ0=";
          };
          hostdzire-sfo = {
            dualStack = true;
            endpoint = "sjc-0.${baseurl}";
            ipv4 = "10.203.0.22";
            ipv6 = "fd42:203::22";
            publicKey = "MCowBQYDK2VwAyEA5bSezCNGCPGbcjwwRBT8at2v7xvotEAJ+l9DS8bfMRo=";
          };
          vmrack-lax = {
            endpoint = "lax-1.${baseurl}";
            ipv4 = "10.203.0.23";
            ipv6 = "fd42:203::23";
            publicKey = "MCowBQYDK2VwAyEAoJqu1kceg0UIsqlVHkkBkWKmoH6qC73hvm7e1lAPTbg=";
          };
          netcup-mnz = {
            dualStack = true;
            endpoint = "mnz-0.${baseurl}";
            ipv4 = "10.203.0.24";
            ipv6 = "fd42:203::24";
            publicKey = "MCowBQYDK2VwAyEA36Mkx/5pjnVLKh4HJ9uh3qQNuDCXzO1phlD4DEd8ES0=";
          };
          cloudnium-lax = {
            dualStack = true;
            endpoint = "lax-2.${baseurl}";
            ipv4 = "10.203.0.25";
            ipv6 = "fd42:203::25";
            publicKey = "MCowBQYDK2VwAyEAKUx+lmypr6aJSZSINXsTNSgaFAFJ0c3f3H2w2V4fWBI=";
          };
          moecloud-sjc = {
            endpoint = "sjc-1.${baseurl}";
            ipv4 = "10.203.0.26";
            ipv6 = "fd42:203::26";
            publicKey = "MCowBQYDK2VwAyEAUorS8qi1XuWUjGr7h+ZJ1t93KwiqwfueydSFvZY2EOo=";
          };
          vmiss-lax = {
            dualStack = true;
            endpoint = "lax-3.${baseurl}";
            ipv4 = "10.203.0.27";
            ipv6 = "fd42:203::27";
            publicKey = "MCowBQYDK2VwAyEAdfZipMMgZ+B+zKXUHBQ+M/fQ6qEPmj1a/gTgHZhxdqY=";
          };
          raksmart-nyc = {
            endpoint = "nyc-0.${baseurl}";
            ipv4 = "10.203.0.28";
            ipv6 = "fd42:203::28";
            publicKey = "MCowBQYDK2VwAyEAqgH0bBvnaLyJOi8ASOYrMQ4qhuuo8m0ShFquA9gDTBE=";
          };
          google-west = {
            endpoint = "pdx-0.${baseurl}";
            ipv4 = "10.203.0.30";
            ipv6 = "fd42:203::30";
            publicKey = "MCowBQYDK2VwAyEAZ9klOv0f3TuOZiJ4Ie+YkApNjoZDOvic5m5YOkekfzM=";
          };
          google-east = {
            endpoint = "chs-0.${baseurl}";
            ipv4 = "10.203.0.31";
            ipv6 = "fd42:203::31";
            publicKey = "MCowBQYDK2VwAyEAqqz6YqgH6wRBhFrpKyUW5oVuBZnTjrAREPc3PqnCaos=";
          };
        };
    };

    privateKeyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Ed25519 PKCS#8 PEM private key; defaults to the ranet_private_key SOPS secret.";
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = lib.allUnique (lib.mapAttrsToList (_: node: node.ipv4) cfg.nodes);
          message = "ranet IPv4 addresses must be unique.";
        }
        {
          assertion = lib.allUnique (lib.mapAttrsToList (_: node: node.ipv6) cfg.nodes);
          message = "ranet IPv6 addresses must be unique.";
        }
      ];
    }

    (lib.mkIf enabled {
      secretspec = lib.mkIf (cfg.privateKeyFile == null) {
        enable = true;
        secrets.ranet_private_key = {
          description = "ranet mesh private key";
          providers = [ "sops-host" ];
        };
      };

      # swanctl --list-sas and birdc -s /run/bird-ranet/bird.ctl are the first
      # tools to run when inspecting ranet tunnels or Babel-RTT paths.
      environment.systemPackages = [
        config.services.strongswan-swanctl.package
        pkgs.bird2
      ];

      networking.firewall = {
        allowedUDPPorts = [ port ];
        extraInputRules = lib.mkMerge [
          ''
            iifname "${linkPrefix}*" udp dport ${toString babelPort} accept
          ''
          # Runs after every service allow rule in nixos-fw's input-allow chain,
          # so any matching packet here is an unauthorized ranet connection about to be dropped.
          (lib.mkAfter ''
            iifname "${linkPrefix}*" tcp flags & (fin|syn|rst|ack) == syn ip daddr != 224.0.0.0/4 ct state new limit rate 10/minute burst 20 packets log prefix "ranet-tripwire kind=probe: "
            iifname "${linkPrefix}*" tcp flags & (fin|syn|rst|ack) == syn ip6 daddr != ff00::/8 ct state new limit rate 10/minute burst 20 packets log prefix "ranet-tripwire kind=probe: "
            iifname "${linkPrefix}*" meta l4proto udp ip daddr != 224.0.0.0/4 ct state new limit rate 10/minute burst 20 packets log prefix "ranet-tripwire kind=probe: "
            iifname "${linkPrefix}*" meta l4proto udp ip6 daddr != ff00::/8 ct state new limit rate 10/minute burst 20 packets log prefix "ranet-tripwire kind=probe: "
          '')
        ];
      };
      my.networking.usedUDPPorts = {
        ranet = port;
        ranet-babel = babelPort;
      };

      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = lib.mkDefault 1;
        "net.ipv6.conf.all.forwarding" = lib.mkDefault 1;
      };

      # Allow transit strictly between ranet XFRM links for the management
      # prefixes (so Babel-RTT can route around slow or broken direct links),
      # while still blocking forwarding to/from public, DN42, or containers.
      networking.nftables.tables.ranet = {
        family = "inet";
        content =
          lib.optionalString (sshPorts != [ ]) ''
            chain input {
              type filter hook input priority filter; policy accept;
              iifname "${linkPrefix}*" tcp dport { ${
                lib.concatMapStringsSep ", " toString sshPorts
              } } tcp flags & (fin|syn|rst|ack) == syn ct state new limit rate 5/minute burst 5 packets log prefix "ranet-tripwire kind=ssh: "
            }
          ''
          + ''
            chain forward {
              # Log ranet boundary violations before dn42-forward drops them.
              type filter hook forward priority filter - 1; policy accept;
              iifname "${linkPrefix}*" oifname "${linkPrefix}*" ip saddr 10.203.0.0/24 ip daddr 10.203.0.0/24 accept
              iifname "${linkPrefix}*" oifname "${linkPrefix}*" ip6 saddr fd42:203::/64 ip6 daddr fd42:203::/64 accept
              iifname "${linkPrefix}*" limit rate 5/minute burst 10 packets log prefix "ranet-tripwire kind=fwd: "
              iifname "${linkPrefix}*" drop
              oifname "${linkPrefix}*" limit rate 5/minute burst 10 packets log prefix "ranet-tripwire kind=fwd: "
              oifname "${linkPrefix}*" drop
            }
          '';
      };

      # Holds the management addresses so services can bind them before any
      # tunnel is up.
      systemd.network.netdevs."20-${dummy}".netdevConfig = {
        Name = dummy;
        Kind = "dummy";
      };
      systemd.network.networks."20-${dummy}" = {
        matchConfig.Name = dummy;
        address = [
          "${local.ipv4}/32"
          "${local.ipv6}/128"
        ];
        # Until Babel installs a host route, the default route would carry
        # management traffic out the public interface with a public source
        # address; sockets opened then keep that source and trip the forward
        # tripwire on transit nodes once the mesh converges.
        routes = [
          {
            Destination = "10.203.0.0/24";
            Type = "unreachable";
          }
          {
            Destination = "fd42:203::/64";
            Type = "unreachable";
          }
        ];
        linkConfig.RequiredForOnline = "no";
      };

      # Global networkd wait-online is disabled on servers and ranet has
      # RequiredForOnline=no, so wait specifically for the dummy interface to
      # finish configuring both management addresses before strongSwan or
      # services binding the management IP start.
      systemd.services.ranet-ready = {
        description = "Wait for ranet management addresses";
        after = [ "systemd-networkd.service" ];
        wants = [ "systemd-networkd.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${config.systemd.package}/lib/systemd/systemd-networkd-wait-online --interface=${dummy}:routable --ipv4 --ipv6 --timeout=30";
        };
      };

      systemd.services.strongswan-swanctl = {
        after = [ "ranet-ready.service" ];
        wants = [ "ranet-ready.service" ];
      };

      services.strongswan-swanctl = {
        enable = true;
        # ranet runs IKE and ESP on the NAT-T port alone; 0 keeps charon off
        # UDP 500.
        #
        # charon loads every built plugin by default. With ranet's 0.0.0.0/0
        # traffic selectors farp would answer ARP for any address on the
        # provider LAN, so only the plugins this mesh uses are loaded.
        strongswan.extraConfig = ''
          charon-systemd {
            journal {
              net = 0
              enc = 0
            }
          }
          charon {
            port = 0
            port_nat_t = ${toString port}
            load = random nonce openssl pem pkcs1 pkcs8 pubkey kdf kernel-netlink socket-default vici updown
          }
        '';
      };

      environment.etc = {
        "ranet/config.json".source = ranetConfig;
        "ranet/registry.json".source = registry;
        "bird-ranet.conf".source = birdConfig;
      };

      systemd.services.ranet = {
        description = "ranet management mesh";
        bindsTo = [ "strongswan-swanctl.service" ];
        after = [
          "network-online.target"
          "nss-lookup.target"
          "strongswan-swanctl.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        # Reload reconciles in place; a restart would run ExecStop (`ranet down`)
        # and drop every tunnel. With reloadIfChanged = true, both unit changes
        # and restartTriggers invoke ExecReload instead of ExecStop+ExecStart.
        restartTriggers = [
          ranetConfig
          registry
        ];
        reloadIfChanged = true;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${ranet} up";
          ExecReload = "${ranet} up";
          ExecStop = "${ranet} down";
          Restart = "on-failure";
          RestartSec = 10;
        };
      };

      # Dedicated BIRD instance for ranet Babel-RTT, completely separate from
      # DN42's services.bird (separate process, config, socket, and prefixes).
      my.systemd.harden = [ "bird-ranet" ];
      systemd.services.bird-ranet = {
        description = "BIRD Babel-RTT daemon for ranet management mesh";
        after = [ "ranet-ready.service" ];
        wants = [ "ranet-ready.service" ];
        wantedBy = [ "multi-user.target" ];
        reloadTriggers = [ birdConfig ];
        serviceConfig = {
          Type = "simple";
          DynamicUser = true;
          RuntimeDirectory = "bird-ranet";
          RuntimeDirectoryMode = "0755";
          AmbientCapabilities = [
            "CAP_NET_ADMIN"
            "CAP_NET_BIND_SERVICE"
            "CAP_NET_RAW"
          ];
          CapabilityBoundingSet = [
            "CAP_NET_ADMIN"
            "CAP_NET_BIND_SERVICE"
            "CAP_NET_RAW"
          ];
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
            "AF_NETLINK"
          ];
          ExecStartPre = lib.getExe birdPrepare;
          ExecStart = "${pkgs.bird2}/bin/bird -f -c /etc/bird-ranet.conf -s ${birdSocket}";
          ExecReload = "${pkgs.bird2}/bin/birdc -s ${birdSocket} configure";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };

      # ranet resolves endpoint names only when it runs, so re-run it to follow
      # DNS changes and to dial peers that were unresolvable or down.
      systemd.services.ranet-reload = {
        startAt = "*:0/15";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${config.systemd.package}/bin/systemctl reload-or-restart ranet.service";
        };
      };
    })
  ];
}
