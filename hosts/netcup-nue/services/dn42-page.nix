{
  config,
  lib,
  pkgs,
  ...
}:
let
  clearnetDomain = "dn42.diffumist.me";
  dn42Domain = "diffumist.dn42";
  mesh = config.my.services.dn42.mesh;

  networkJson = pkgs.writeText "dn42-network.json" (
    builtins.toJSON {
      asn = mesh.asn;
      as_name = "AS-DIFFUMIST-DN42";
      maintainer = "DIFFUMIST-MNT";
      ipv4_pool = mesh.ipv4Pool;
      ipv6_pool = mesh.ipv6Pool;
      link_local = "fe80::642";
      mtu = 1420;
      domain = dn42Domain;
      contact = "dn42@diffumist.me";
      telegram = "https://t.me/Diffumist";
      matrix = "https://matrix.to/#/@diffumist:mux.im";
      autopeer_url = "https://peering.diffumist.me";
      autopeer_dn42_url = "https://peering.diffumist.dn42";
      flapalerted_url = "https://flap-dn42.diffumist.me";
      nodes = lib.sort (a: b: a.id < b.id) (
        lib.mapAttrsToList (
          name: node:
          let
            autopeer = node.autopeer or true;
          in
          {
            inherit name autopeer;
            inherit (node)
              id
              endpoint
              ipv4
              ipv6
              location
              provider
              region
              country
              capacity
              ;
            passive = node.passive or false;
          }
          // lib.optionalAttrs autopeer {
            inherit (node) publicKey;
          }
        ) mesh.nodes
      );
      links = map (
        link:
        let
          parts = lib.splitString "-" (lib.removePrefix "wg-" link.name);
        in
        {
          a = builtins.elemAt parts 0;
          b = builtins.elemAt parts 1;
        }
      ) mesh.links;
    }
  );

  site = pkgs.dn42-page.override { inherit networkJson; };
in
{
  my.services.caddy = {
    enable = true;
    virtualHosts = {
      ${clearnetDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
      };
      ${dn42Domain} = { };
    };
  };

  services.caddy.virtualHosts = {
    ${clearnetDomain}.extraConfig = ''
      root * ${site}
      file_server
    '';
    ${dn42Domain}.extraConfig = ''
      tls {
        issuer acme {
          dir https://acme.burble.dn42/v1/dn42/acme/directory
          email services@diffumist.me
        }
      }
      root * ${site}
      file_server
    '';
  };
}
