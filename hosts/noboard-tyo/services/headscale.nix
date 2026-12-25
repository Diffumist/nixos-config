{
  config,
  pkgs,
  ...
}:
let
  domain = "scale.503418.xyz";
  port = 8080;
  metricsPort = 9091;
  aclPolicy = pkgs.writeText "headscale-acl.hujson" (
    builtins.toJSON {
      tagOwners."tag:server" = [ "me@diffumist.me" ];
      acls = [
        {
          action = "accept";
          src = [ "autogroup:member" ];
          dst = [
            "autogroup:member:*"
            "tag:server:*"
          ];
        }
      ];
    }
  );
in
{
  secretspec = {
    enable = true;
    secrets.headscale_oidc_client_secret = {
      description = "Pocket ID OIDC client secret for Headscale";
      providers = [ "sops-host" ];
      owner = config.services.headscale.user;
      group = config.services.headscale.group;
      mode = "0400";
      restartUnits = [ "headscale.service" ];
    };
  };

  services.headscale = {
    enable = true;
    address = "127.0.0.1";
    inherit port;
    settings = {
      server_url = "https://${domain}";
      metrics_listen_addr = "127.0.0.1:${toString metricsPort}";
      dns = {
        base_domain = "ts.internal";
        magic_dns = true;
        override_local_dns = false;
      };
      oidc = {
        issuer = "https://id.418.cat";
        only_start_if_oidc_is_available = false;
        client_id = "headscale";
        client_secret_path = config.secretspec.secrets.headscale_oidc_client_secret.path;
        allowed_users = [ "me@diffumist.me" ];
        pkce = {
          enabled = true;
          method = "S256";
        };
      };
      policy = {
        mode = "file";
        path = aclPolicy;
      };
    };
  };

  my.systemd.harden = [ "headscale" ];
  my.networking.usedTCPPorts = {
    headscale = config.services.headscale.port;
    headscale-metrics = metricsPort;
  };

  services.vmagent.prometheusConfig.scrape_configs = [
    {
      job_name = "integrations/headscale";
      static_configs = [
        {
          targets = [ "127.0.0.1:${toString metricsPort}" ];
          labels.instance = config.networking.hostName;
        }
      ];
    }
  ];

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
