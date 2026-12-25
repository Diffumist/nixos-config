{
  config,
  ...
}:
let
  domain = "scale.503418.xyz";
  port = 8080;
in
{
  services.headscale = {
    enable = true;
    address = "127.0.0.1";
    inherit port;
    settings = {
      server_url = "https://${domain}";
      dns = {
        base_domain = "ts.internal";
        magic_dns = true;
        override_local_dns = false;
      };
    };
  };

  my.systemd.harden = [ "headscale" ];
  my.networking.usedTCPPorts.headscale = config.services.headscale.port;

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareACME = true;
      enableCompression = false;
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';
}
