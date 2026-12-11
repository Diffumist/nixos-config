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
    providers.sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
    secrets."ntfy/in_pub_auth_b64" = {
      description = "Base64-encoded Bearer auth query value for ntfy in-* topics";
      providers = [ "sops-ntfy" ];
    };

    templates."flapalerted-webhook.env" = {
      restartUnits = [ "flapalerted.service" ];
      content = ''
        FA_webhookUrlStart=https://ntfy.diffumist.me/in-net?auth=${
          config.secretspec.placeholder."ntfy/in_pub_auth_b64"
        }&title=FlapAlerted%20DN42%20flap%20started&tags=dn42,flap
        FA_webhookUrlEnd=https://ntfy.diffumist.me/in-net?auth=${
          config.secretspec.placeholder."ntfy/in_pub_auth_b64"
        }&title=FlapAlerted%20DN42%20flap%20ended&tags=dn42,flap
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
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy [${flapalertedAddress}]:${toString frontendPort}
  '';
}
