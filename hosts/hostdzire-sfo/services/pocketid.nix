{
  config,
  inputs,
  ...
}:
let
  domain = "id.418.cat";
  database = config.services.pocket-id.user;
  port = 1411;
in
{
  secretspec = {
    enable = true;
    providers.sops-pocketid = "sops:../nixos-secrets/hosts/hostdzire-sfo/services/pocketid.yaml";
    secrets = {
      "pocketid/encryption_key" = {
        description = "Pocket ID encryption key";
        providers = [ "sops-pocketid" ];
        owner = config.services.pocket-id.user;
        group = config.services.pocket-id.group;
        restartUnits = [ "pocket-id.service" ];
      };
      "pocketid/static_api_key" = {
        description = "Pocket ID static API key";
        providers = [ "sops-pocketid" ];
        owner = config.services.pocket-id.user;
        group = config.services.pocket-id.group;
        restartUnits = [ "pocket-id.service" ];
      };
    };
  };

  services.pocket-id = {
    enable = true;
    credentials = {
      ENCRYPTION_KEY = config.secretspec.secrets."pocketid/encryption_key".path;
      STATIC_API_KEY = config.secretspec.secrets."pocketid/static_api_key".path;
    };
    settings = {
      APP_URL = "https://${domain}";
      APP_NAME = "DiftNet";
      DB_CONNECTION_STRING = "postgresql:///${database}?host=/run/postgresql";
      HOST = "127.0.0.1";
      PORT = port;
      TRUST_PROXY = true;
      UI_CONFIG_DISABLED = true;
      ALLOW_INSECURE_CALLBACK_URLS = false;
    };
  };

  my.services.postgresql.ensureLocalDatabases = [ database ];

  my.systemd.harden = [ "pocket-id" ];
  systemd.services.pocket-id = {
    confinement.enable = true;
    serviceConfig.BindPaths = [
      "/var/lib/pocket-id"
      "/run/postgresql"
    ];
    requires = [ "postgresql.service" ];
    after = [ "postgresql.service" ];
  };

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
      reaction = {
        enable = true;
        name = "pocketid-caddy";
        methods = [ "POST" ];
        uriRegex = "/api/(?:webauthn/login/finish|one-time-access-token/[^\"?]+|one-time-access-email)";
        statuses = [
          401
          403
          429
        ];
        retry = 5;
      };
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';

  my.networking.usedTCPPorts.pocket-id = port;
}
