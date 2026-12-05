{ config, ... }:
let
  domain = "flap-dn42.diffumist.me";
  flapalertedAddress = config.my.services.dn42.flapDamping.serverAddress;
  frontendPort = 11791;
in
{
  my.services.dn42.flapDamping.runServer = true;

  secretspec = {
    enable = true;
    secrets.bark_device_key = {
      description = "Bark push notification device key";
      providers = [ "sops-host" ];
    };

    templates."flapalerted-webhook.env" = {
      restartUnits = [ "flapalerted.service" ];
      content = ''
        FA_webhookUrlStart=http://bark.diffumist.me/${config.secretspec.placeholder.bark_device_key}/FlapAlerted/DN42%20route%20flap%20started
        FA_webhookUrlEnd=http://bark.diffumist.me/${config.secretspec.placeholder.bark_device_key}/FlapAlerted/DN42%20route%20flap%20ended
        FA_webhookInstanceName=noboard
      '';
    };
  };

  systemd.services.flapalerted.serviceConfig.EnvironmentFile =
    config.secretspec.templates."flapalerted-webhook.env".path;

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
    };
  };
  my.services.go-away.backends.${domain}.target =
    "http://[${flapalertedAddress}]:${toString frontendPort}";
  services.caddy.virtualHosts.${domain}.extraConfig = config.my.services.go-away.caddyProxy;
}
