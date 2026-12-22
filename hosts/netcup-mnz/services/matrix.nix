{ config, ... }:
let
  domain = "mux.im";
  port = 6167;
in
{
  secretspec = {
    enable = true;
    secrets = {
      tuwunel_registration_token = {
        description = "Tuwunel Matrix registration token";
        providers = [ "sops-host" ];
        owner = config.services.matrix-tuwunel.user;
        restartUnits = [ "tuwunel.service" ];
      };
      tuwunel_oidc_secret = {
        description = "Tuwunel Matrix OIDC client secret";
        providers = [ "sops-host" ];
        owner = config.services.matrix-tuwunel.user;
        restartUnits = [ "tuwunel.service" ];
      };
    };
  };

  services.matrix-tuwunel = {
    enable = true;
    settings.global = {
      server_name = domain;
      port = [ port ];
      allow_registration = false;
      registration_token_file = config.secretspec.secrets.tuwunel_registration_token.path;
      media.url_preview = {
        domain_explicit_allowlist = [ "*" ];
      };
      identity_provider = [
        {
          brand = "PocketID";
          client_id = "0f44bde0-a99b-4e16-b1a9-876f8c55196c";
          client_secret_file = config.secretspec.secrets.tuwunel_oidc_secret.path;
          unique_id_fallbacks = false;
          trusted = true;
          issuer_url = "https://id.418.cat";
          callback_url = "https://mux.im/_matrix/client/unstable/login/sso/callback/0f44bde0-a99b-4e16-b1a9-876f8c55196c";
        }
      ];
    };
  };

  my.systemd.harden = [ "tuwunel" ];
  systemd.services.tuwunel = {
    confinement = {
      enable = true;
      # TUWUNEL_CONFIG is passed via Environment rather than ExecStart.
      fullUnit = true;
    };
    serviceConfig.BindReadOnlyPaths = [
      config.secretspec.secrets.tuwunel_registration_token.path
      config.secretspec.secrets.tuwunel_oidc_secret.path
    ];
  };

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
      reaction = {
        enable = true;
        name = "matrix-caddy";
        methods = [ "POST" ];
        uriRegex = "/_matrix/client/[^\"?]+/login";
        statuses = [
          401
          403
        ];
        retry = 5;
      };
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    # Delegation lets federation and clients use 443 instead of 8448.
    handle /.well-known/matrix/server {
      header Content-Type application/json
      respond `{"m.server":"${domain}:443"}`
    }

    handle /.well-known/matrix/client {
      header Content-Type application/json
      header Access-Control-Allow-Origin "*"
      respond `{"m.homeserver":{"base_url":"https://${domain}"}}`
    }

    handle /_matrix/* {
      reverse_proxy 127.0.0.1:${toString port}
    }

    handle {
      respond 404
    }
  '';

  my.networking.usedTCPPorts.tuwunel = port;
}
