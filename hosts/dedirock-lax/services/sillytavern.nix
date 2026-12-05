{ config, ... }:
{
  services.sillytavern = {
    enable = true;
    configFile = "/var/lib/SillyTavern/config.mutable.yaml";
    listen = false;
    listenAddressIPv4 = "127.0.0.1";
    port = 8002;
    whitelist = false;
  };

  my.systemd.harden = [ "sillytavern" ];
  # SillyTavern runs on Node.js (V8 JIT requires W+X mappings).
  systemd.services.sillytavern.serviceConfig.MemoryDenyWriteExecute = false;

  systemd.tmpfiles.rules = [
    "C /var/lib/SillyTavern/config.mutable.yaml 0600 sillytavern sillytavern - ${config.services.sillytavern.package}/lib/node_modules/sillytavern/config.yaml"
  ];

  my.services.caddy = {
    enable = true;
    virtualHosts."tavern.diffumist.me" = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
      oauth2ForwardAuth = "oauth.diffumist.me";
    };
  };
  my.services.go-away.backends."tavern.diffumist.me".target =
    "http://127.0.0.1:${toString config.services.sillytavern.port}";
  services.caddy.virtualHosts."tavern.diffumist.me".extraConfig =
    config.my.services.go-away.caddyProxy;

  my.networking.usedTCPPorts.sillytavern = config.services.sillytavern.port;
}
