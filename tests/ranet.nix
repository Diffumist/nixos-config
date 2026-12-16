# Three-node VM check for profiles/common/services/ranet.nix:
#   nix-build tests/ranet.nix
let
  flake = builtins.getFlake (toString ./..);
  pkgs = flake.legacyPackages.x86_64-linux;
  helpers = import ../fn/helpers { lib = pkgs.lib; };

  # Import-from-derivation: throwaway keys are generated at build time so no
  # private key is committed.
  keys = pkgs.runCommand "ranet-test-keys" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    for n in a b c; do
      openssl genpkey -algorithm ed25519 -out $out/$n.key
      openssl pkey -in $out/$n.key -pubout -outform DER | base64 -w0 > $out/$n.pub
    done
  '';

  mkNode = name: {
    imports = [
      (
        { config, lib, ... }:
        {
          options.my.systemd.harden = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
          config.systemd.services = lib.genAttrs config.my.systemd.harden (_: {
            serviceConfig = helpers.systemd.serviceHarden;
          });
        }
      )
      ../modules/system/used-ports.nix
      # Run under the server kernel baseline: it blocks modules, and once blocked ESP.
      ../profiles/common/kernel.nix
      ../profiles/common/services/ranet.nix
      flake.inputs.secretspec-nix.nixosModules.default
    ];
    _module.args = {
      hostName = name;
    };

    networking.nftables.enable = true;
    networking.useNetworkd = true;
    # Match profiles/base/server.nix so ranet-ready.service is actually exercised.
    systemd.network.wait-online.enable = false;

    my.services.ranet = {
      privateKeyFile = "${keys}/${name}.key";
      nodes = {
        a = {
          dualStack = true;
          endpoint = "a";
          ipv4 = "10.203.0.1";
          ipv6 = "fd42:203::1";
          publicKey = builtins.readFile "${keys}/a.pub";
        };
        b = {
          endpoint = "b";
          ipv4 = "10.203.0.2";
          ipv6 = "fd42:203::2";
          publicKey = builtins.readFile "${keys}/b.pub";
        };
        c = {
          dualStack = true;
          endpoint = "c";
          ipv4 = "10.203.0.3";
          ipv6 = "fd42:203::3";
          publicKey = builtins.readFile "${keys}/c.pub";
        };
        # Reserved address without a key must stay out of the registry.
        d = {
          endpoint = "d";
          ipv4 = "10.203.0.4";
          ipv6 = "fd42:203::4";
        };
      };
    };
  };
in
pkgs.testers.runNixOSTest {
  name = "ranet";
  nodes = {
    a = mkNode "a";
    b = mkNode "b";
    c = mkNode "c";
  };
  testScript = ''
    start_all()
    for node in (a, b, c):
        node.wait_for_unit("ranet.service")
        node.wait_for_unit("bird-ranet.service")

    # Management addresses are learned by bird-ranet over the XFRM links.
    a.wait_until_succeeds("ping -c1 -W1 10.203.0.2", timeout=60)
    a.wait_until_succeeds("ping -c1 -W1 10.203.0.3", timeout=60)
    b.wait_until_succeeds("ping -c1 -W1 fd42:203::1", timeout=60)
    c.wait_until_succeeds("ping -c1 -W1 fd42:203::1", timeout=60)
    a.succeed("swanctl --list-sas | grep INSTALLED")
    a.wait_until_succeeds("birdc -s /run/bird-ranet/bird.ctl show babel neighbors | grep fe80::10:203:0:2", timeout=60)
    neighbors_c = "birdc -s /run/bird-ranet/bird.ctl show babel neighbors | grep -c 'fe80::10:203:0:3 '"
    a.wait_until_succeeds(f"test $({neighbors_c}) = 2", timeout=90)
    a.succeed("swanctl --list-sas | grep '2001:db8:'")
    b.succeed("test $(ip -o link show type xfrm | wc -l) = 2")
    a.succeed("ip route get 10.203.0.2 | grep 'src 10.203.0.1'")
    a.succeed("ip -6 route get fd42:203::2 | grep 'src fd42:203::1'")

    # Plugins that act on the underlay LAN must stay unloaded.
    a.succeed("swanctl --stats | grep -w updown")
    a.fail("swanctl --stats | grep -wE 'farp|dhcp|forecast|stroke'")
    a.succeed("nft list table inet ranet | grep 'ranet-\\*'")
    a.fail("ip route get 10.203.0.4 | grep ranet-")
    # Management destinations without a Babel route must not follow the default route.
    a.succeed("ip route show type unreachable | grep 10.203.0.0/24")
    a.succeed("ip -6 route show type unreachable | grep fd42:203::/64")

    # Restarting networkd must not bounce strongSwan, bird-ranet, or live tunnels.
    a.succeed("systemctl is-active ranet-ready.service")
    inv_before = a.succeed("systemctl show -p InvocationID --value strongswan-swanctl.service").strip()
    bird_before = a.succeed("systemctl show -p InvocationID --value bird-ranet.service").strip()
    a.systemctl("restart systemd-networkd.service")
    inv_after = a.succeed("systemctl show -p InvocationID --value strongswan-swanctl.service").strip()
    bird_after = a.succeed("systemctl show -p InvocationID --value bird-ranet.service").strip()
    assert inv_before == inv_after, f"strongswan-swanctl restarted: {inv_before} != {inv_after}"
    assert bird_before == bird_after, f"bird-ranet restarted: {bird_before} != {bird_after}"
    a.succeed("ping -c1 -W1 10.203.0.2")
    b.succeed("ping -c1 -W1 fd42:203::1")

    # A daemon restart replaces the SA; the kept link must carry the new one.
    b.systemctl("restart strongswan-swanctl.service")
    b.wait_for_unit("ranet.service")
    a.wait_until_succeeds("ping -c1 -W1 10.203.0.2", timeout=90)
    b.succeed("ping -c1 -W1 fd42:203::1")
    assert a.succeed("ip -o link show type xfrm | wc -l").strip() == "3"

    # IPv6 keeps a <-> c direct when the IPv4 underlay fails.
    c_ip = a.succeed("getent ahostsv4 c | awk 'NR==1 { print $1 }'").strip()
    a_ip = c.succeed("getent ahostsv4 a | awk 'NR==1 { print $1 }'").strip()
    a.succeed(f"nft add table inet cut_ac && nft add chain inet cut_ac out '{{ type filter hook output priority 0; }}' && nft add rule inet cut_ac out ip daddr {c_ip} udp dport 13000 drop")
    c.succeed(f"nft add table inet cut_ac && nft add chain inet cut_ac out '{{ type filter hook output priority 0; }}' && nft add rule inet cut_ac out ip daddr {a_ip} udp dport 13000 drop")
    a.wait_until_succeeds(f"test $({neighbors_c}) = 1", timeout=90)
    a.succeed("ip route get 10.203.0.3 | grep fe80::10:203:0:3")
    a.succeed("ping -c1 -W2 10.203.0.3")
    a.succeed("ping -c1 -W2 fd42:203::3")

    # Only a and c have IPv6 endpoints. Losing both paths forces transit via b.
    for node in (a, c):
        node.succeed("nft add rule inet cut_ac out meta nfproto ipv6 udp dport 13000 drop")

    a.wait_until_succeeds("ip route get 10.203.0.3 | grep fe80::10:203:0:2", timeout=90)
    a.wait_until_succeeds("ip -6 route get fd42:203::3 | grep fe80::10:203:0:2", timeout=90)
    c.wait_until_succeeds("ip route get 10.203.0.1 | grep fe80::10:203:0:2", timeout=90)
    c.wait_until_succeeds("ip -6 route get fd42:203::1 | grep fe80::10:203:0:2", timeout=90)
    a.succeed("ping -c1 -W2 10.203.0.3")
    a.succeed("ping -c1 -W2 fd42:203::3")

    # Restoring direct a <-> c underlay brings the direct route back.
    a.succeed("nft delete table inet cut_ac")
    c.succeed("nft delete table inet cut_ac")
    a.wait_until_succeeds(f"test $({neighbors_c}) = 2", timeout=90)
    a.wait_until_succeeds("ip route get 10.203.0.3 | grep fe80::10:203:0:3", timeout=90)
    a.wait_until_succeeds("ip -6 route get fd42:203::3 | grep fe80::10:203:0:3", timeout=90)
    c.wait_until_succeeds("ip route get 10.203.0.1 | grep fe80::10:203:0:1", timeout=90)
    c.wait_until_succeeds("ip -6 route get fd42:203::1 | grep fe80::10:203:0:1", timeout=90)
    a.succeed("ping -c1 -W2 10.203.0.3")
    a.succeed("ping -c1 -W2 fd42:203::3")
  '';
}
