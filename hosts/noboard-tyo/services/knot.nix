{ config, ... }:
let
  authoritativeDns = config.my.services.dn42.authoritativeDns;
  ipv4 = "172.22.64.68";
  ipv6 = "fd22:1056:95a4:4::1";
  primaryIpv4 = "172.22.64.66";
  primaryIpv6 = "fd22:1056:95a4:2::1";
  domain = "diffumist.dn42";
  telephonyDomain = "2.4.6.0.4.2.4.0.tel.dn42";
  ipv4ReverseDomain = "64/27.64.22.172.in-addr.arpa";
  ipv6ReverseDomain = "4.a.5.9.6.5.0.1.2.2.d.f.ip6.arpa";
  dnsPort = 53;
  inherit (authoritativeDns) tsigKeyAlgorithm tsigKeyName;
in
{
  secretspec = {
    enable = true;
    secrets.powerdns_tsig_secret = {
      description = "PowerDNS/Knot TSIG shared secret";
      providers = [ "sops-host" ];
    };
    templates."knot-tsig.conf" = {
      owner = "knot";
      group = "knot";
      mode = "0440";
      restartUnits = [ "knot.service" ];
      content = ''
        key:
          - id: ${tsigKeyName}
            algorithm: ${tsigKeyAlgorithm}
            secret: ${config.secretspec.placeholder.powerdns_tsig_secret}
      '';
    };
  };

  services.knot = {
    enable = true;
    keyFiles = [ config.secretspec.templates."knot-tsig.conf".path ];
    settings = {
      server = {
        listen = [
          "${ipv4}@${toString dnsPort}"
          "${ipv6}@${toString dnsPort}"
        ];
      };

      mod-rrl = [
        {
          id = "default";
          rate-limit = 50;
          slip = 2;
          whitelist = [
            primaryIpv4
            primaryIpv6
          ];
        }
      ];

      template = [
        {
          id = "default";
          global-module = "mod-rrl/default";
        }
      ];

      remote = [
        {
          id = "ns1";
          address = [
            "${primaryIpv4}@53"
            "${primaryIpv6}@53"
          ];
          key = tsigKeyName;
        }
      ];

      acl = [
        {
          id = "primary_notify";
          address = [
            primaryIpv4
            primaryIpv6
          ];
          key = tsigKeyName;
          action = "notify";
        }
      ];

      zone = [
        {
          domain = domain;
          file = "/var/lib/knot/${domain}.zone";
          master = "ns1";
          acl = "primary_notify";
        }
        {
          domain = telephonyDomain;
          file = "/var/lib/knot/${telephonyDomain}.zone";
          master = "ns1";
          acl = "primary_notify";
        }
        {
          domain = ipv4ReverseDomain;
          file = "/var/lib/knot/ipv4-reverse.zone";
          master = "ns1";
          acl = "primary_notify";
        }
        {
          domain = ipv6ReverseDomain;
          file = "/var/lib/knot/ipv6-reverse.zone";
          master = "ns1";
          acl = "primary_notify";
        }
      ];
    };
  };

  my.systemd.harden = [ "knot" ];

  networking.firewall.extraInputRules = ''
    iifname "wg-*" tcp dport ${toString dnsPort} accept
    iifname "wg-*" udp dport ${toString dnsPort} accept
  '';

  my.services.dn42.mesh.extraInputRules = ''
    tcp dport ${toString dnsPort} accept
    udp dport ${toString dnsPort} accept
  '';

  my.networking = {
    usedTCPPorts.knot-dns = dnsPort;
    usedUDPPorts.knot-dns = dnsPort;
  };
}
