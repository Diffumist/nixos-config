{ inputs, ... }:
{
  my.services.dn42.autopeer = {
    enable = true;
    frontend = "netcup-nue";
  };

  my.services.dn42.metrics.enable = true;

  my.services.dn42.recursor = {
    enable = true;
    ipv4 = "172.22.64.94";
    ipv6 = "fd22:1056:95a4::53";
  };

  my.services.dn42.mesh = {
    enable = true;
    asn = 4242420642;
    ipv4Pool = "172.22.64.64/27";
    ipv6Pool = "fd22:1056:95a4::/48";
    roaRegistry = inputs.dn42-registry;

    flapDamping.serverAddress = "fd22:1056:95a4:4::1179";

    nodes = import ./dn42-nodes.nix;

    # K3,3 backbone + chn0 spoke; static OSPF costs are measured baseline RTT in ms.
    links = [
      {
        name = "wg-ams0-sjc0";
        port = 42420;
        cost = 144;
        a4 = "192.168.242.2";
        b4 = "192.168.242.3";
        a6 = "fd22:1056:95a4:ffff::2";
        b6 = "fd22:1056:95a4:ffff::3";
        aLinkLocal = "fe80::642:2";
        bLinkLocal = "fe80::642:3";
      }
      {
        name = "wg-sjc0-lax0";
        port = 42422;
        cost = 12;
        a4 = "192.168.242.8";
        b4 = "192.168.242.9";
        a6 = "fd22:1056:95a4:ffff::8";
        b6 = "fd22:1056:95a4:ffff::9";
        aLinkLocal = "fe80::642:8";
        bLinkLocal = "fe80::642:9";
      }
      {
        name = "wg-sjc0-tyo0";
        port = 42423;
        cost = 107;
        ipVersion = 6;
        a4 = "192.168.242.10";
        b4 = "192.168.242.11";
        a6 = "fd22:1056:95a4:ffff::10";
        b6 = "fd22:1056:95a4:ffff::11";
        aLinkLocal = "fe80::642:10";
        bLinkLocal = "fe80::642:11";
      }
      {
        name = "wg-ams0-hkg0";
        port = 42425;
        cost = 177;
        a4 = "192.168.242.14";
        b4 = "192.168.242.15";
        a6 = "fd22:1056:95a4:ffff::14";
        b6 = "fd22:1056:95a4:ffff::15";
        aLinkLocal = "fe80::642:14";
        bLinkLocal = "fe80::642:15";
      }
      {
        name = "wg-lax0-hkg0";
        port = 42426;
        cost = 144;
        a4 = "192.168.242.16";
        b4 = "192.168.242.17";
        a6 = "fd22:1056:95a4:ffff::16";
        b6 = "fd22:1056:95a4:ffff::17";
        aLinkLocal = "fe80::642:16";
        bLinkLocal = "fe80::642:17";
      }
      {
        name = "wg-tyo0-hkg0";
        port = 42427;
        cost = 53;
        ipVersion = 6;
        a4 = "192.168.242.18";
        b4 = "192.168.242.19";
        a6 = "fd22:1056:95a4:ffff::18";
        b6 = "fd22:1056:95a4:ffff::19";
        aLinkLocal = "fe80::642:18";
        bLinkLocal = "fe80::642:19";
      }
      {
        name = "wg-ams0-nue0";
        port = 42428;
        cost = 18;
        a4 = "192.168.242.20";
        b4 = "192.168.242.21";
        a6 = "fd22:1056:95a4:ffff::20";
        b6 = "fd22:1056:95a4:ffff::21";
        aLinkLocal = "fe80::642:20";
        bLinkLocal = "fe80::642:21";
      }
      {
        name = "wg-tyo0-nue0";
        port = 42429;
        cost = 245;
        ipVersion = 6;
        a4 = "192.168.242.22";
        b4 = "192.168.242.23";
        a6 = "fd22:1056:95a4:ffff::22";
        b6 = "fd22:1056:95a4:ffff::23";
        aLinkLocal = "fe80::642:22";
        bLinkLocal = "fe80::642:23";
      }
      {
        name = "wg-tyo0-chn0";
        bfd = false;
        port = 42430;
        cost = 50;
        a4 = "192.168.242.24";
        b4 = "192.168.242.25";
        a6 = "fd22:1056:95a4:ffff::24";
        b6 = "fd22:1056:95a4:ffff::25";
        aLinkLocal = "fe80::642:24";
        bLinkLocal = "fe80::642:25";
      }
      {
        name = "wg-lax0-nue0";
        port = 42431;
        cost = 158;
        a4 = "192.168.242.26";
        b4 = "192.168.242.27";
        a6 = "fd22:1056:95a4:ffff::26";
        b6 = "fd22:1056:95a4:ffff::27";
        aLinkLocal = "fe80::642:26";
        bLinkLocal = "fe80::642:27";
      }
    ];
  };
}
