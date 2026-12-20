{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  domain = "grok.503418.xyz";
  port = 8000;
  stateDir = "/var/lib/grok2api";
in
{
  secretspec = {
    enable = true;
    providers.sops-grok2api = "sops:../nixos-secrets/hosts/rabisu-tur/services/grok2api.yaml";
    secrets = {
      grok2api_jwt_secret = {
        description = "Grok2API JWT signing secret";
        providers = [ "sops-grok2api" ];
      };
      grok2api_credential_encryption_key = {
        description = "Grok2API credential encryption key";
        providers = [ "sops-grok2api" ];
      };
      grok2api_admin_password = {
        description = "Grok2API bootstrap admin password";
        providers = [ "sops-grok2api" ];
      };
    };
    templates."grok2api.yaml" = {
      owner = "grok2api";
      group = "grok2api";
      mode = "0400";
      restartUnits = [ "grok2api.service" ];
      content = ''
        server:
          listen: "127.0.0.1:${toString port}"
          trustedProxies:
            - "127.0.0.1"
            - "::1"
        auth:
          secureCookies: true
        secrets:
          jwtSecret: "${config.secretspec.placeholder.grok2api_jwt_secret}"
          credentialEncryptionKey: "${config.secretspec.placeholder.grok2api_credential_encryption_key}"
        bootstrapAdmin:
          username: "admin"
          password: "${config.secretspec.placeholder.grok2api_admin_password}"
        frontend:
          publicApiBaseURL: "https://${domain}"
          staticPath: "${pkgs.grok2api}/share/grok2api/frontend/dist"
        database:
          driver: sqlite
          sqlite:
            path: "${stateDir}/backend.db"
        runtimeStore:
          driver: memory
        media:
          driver: local
          local:
            path: "${stateDir}/media"
      '';
    };
  };

  users.groups.grok2api = { };
  users.users.grok2api = {
    isSystemUser = true;
    group = "grok2api";
    home = stateDir;
  };

  systemd.services.grok2api = helpers.systemd.mkService {
    description = "Grok2API multi-account API gateway";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "simple";
      User = "grok2api";
      Group = "grok2api";
      UMask = "0077";
      StateDirectory = "grok2api";
      StateDirectoryMode = "0700";
      WorkingDirectory = stateDir;
      ExecStart = "${lib.getExe pkgs.grok2api} --config ${
        config.secretspec.templates."grok2api.yaml".path
      }";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareACME = true;
      ranetOnly = true;
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';

  my.networking.usedTCPPorts.grok2api = port;
}
