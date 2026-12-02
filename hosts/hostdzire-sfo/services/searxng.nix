{
  config,
  inputs,
  ...
}:
let
  domain = "search.503418.xyz";
  port = 8888;
  monitor = config.my.services.ranet.nodes.cloudnium-lax;
in
{
  sops = {
    secrets."searxng/secret_key".sopsFile =
      "${inputs.nixos-secrets}/hosts/hostdzire-sfo/services/searxng.yaml";
    secrets."searxng/agent_token".sopsFile =
      "${inputs.nixos-secrets}/hosts/hostdzire-sfo/services/searxng.yaml";
    templates."searxng.env" = {
      content = "SEARXNG_SECRET_KEY=${config.sops.placeholder."searxng/secret_key"}";
      restartUnits = [
        "searx-init.service"
        "searx.service"
      ];
    };
    templates."caddy-searxng.env" = {
      content = "SEARXNG_AGENT_TOKEN=${config.sops.placeholder."searxng/agent_token"}";
      restartUnits = [ "caddy.service" ];
    };
  };

  services.searx = {
    enable = true;
    environmentFile = config.sops.templates."searxng.env".path;
    settings = {
      server = {
        inherit port;
        bind_address = "127.0.0.1";
        base_url = "https://${domain}/";
        secret_key = "$SEARXNG_SECRET_KEY";
      };
      general.contact_url = "mailto:services@diffumist.me";
      search.formats = [
        "html"
        "json"
      ];
    };
  };
  my.networking.usedTCPPorts.searxng = port;
  my.systemd.harden = [ "searx" ];

  my.services.caddy.virtualHosts.${domain} = {
    useCloudflareOriginCert = true;
    cloudflareOnly = true;
  };
  systemd.services.caddy.serviceConfig.EnvironmentFile = [
    config.sops.templates."caddy-searxng.env".path
  ];
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    @gatus {
      method GET
      path /healthz
      remote_ip ${monitor.ipv4} ${monitor.ipv6}
    }
    handle @gatus {
      reverse_proxy 127.0.0.1:${toString port} {
        header_up -Authorization
      }
    }
    @agent header Authorization "Bearer {env.SEARXNG_AGENT_TOKEN}"
    handle @agent {
      reverse_proxy 127.0.0.1:${toString port} {
        header_up -Authorization
      }
    }
    handle {
      respond 401
    }
  '';
}
