{ config, ... }:
let
  port = 8080;
in
{
  secretspec = {
    enable = true;
    secrets.attic_server_token_rs256_secret_base64 = {
      description = "Attic server RS256 signing secret";
      providers = [ "sops-host" ];
    };

    templates."atticd.env" = {
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = [ "atticd.service" ];
      content = ''
        ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=${config.secretspec.placeholder.attic_server_token_rs256_secret_base64}
      '';
    };
  };

  services.atticd = {
    enable = true;
    mode = "monolithic";
    environmentFile = config.secretspec.templates."atticd.env".path;
    settings = {
      listen = "127.0.0.1:${toString port}";
      allowed-hosts = [ "attic.diffumist.me" ];
      api-endpoint = "https://attic.diffumist.me/";
      database.url = "postgresql:///atticd?host=/run/postgresql&user=atticd";
    };
  };

  my.services.postgresql.ensureLocalDatabases = [ "atticd" ];

  my.systemd.harden = [ "atticd" ];
  systemd.services.atticd = {
    confinement.enable = true;
    serviceConfig.BindPaths = [ "/run/postgresql" ];
    requires = [ "postgresql.service" ];
    after = [ "postgresql.service" ];
  };

  my.services.caddy = {
    enable = true;
    virtualHosts."attic.diffumist.me" = {
      acmeWildcardZone = "diffumist.me";
      reaction = {
        enable = true;
        name = "attic-caddy";
        statuses = [
          401
          403
        ];
        retry = 20;
      };
    };
  };
  services.caddy.virtualHosts."attic.diffumist.me".extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';

  my.networking.usedTCPPorts.atticd = port;
}
