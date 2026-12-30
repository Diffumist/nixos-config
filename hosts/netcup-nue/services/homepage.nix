{ pkgs, ... }:
let
  domain = "diffumist.me";
in
{
  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
    };
  };

  services.caddy.virtualHosts.${domain}.extraConfig = ''
    root * ${pkgs.homepage}
    file_server
  '';
}
