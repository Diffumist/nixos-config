{ config, ... }:
let
  domain = "resume.503418.xyz";
  port = 3013;
  database = "rxresume";
in
{
  secretspec = {
    enable = true;
    secrets."reactive-resume/auth_secret" = {
      description = "Reactive Resume auth secret";
      providers = [ "sops-host" ];
    };
    templates."reactive-resume.env" = {
      content = ''
        AUTH_SECRET=${config.secretspec.placeholder."reactive-resume/auth_secret"}
      '';
      restartUnits = [ "podman-reactive-resume.service" ];
    };
  };

  my.services.postgresql.ensureLocalDatabases = [ database ];
  services.postgresql.authentication = ''
    host ${database} ${database} 127.0.0.1/32 trust
  '';

  systemd.tmpfiles.rules = [ "d /var/lib/reactive-resume 0750 1000 1000 -" ];

  virtualisation.oci-containers.containers.reactive-resume = {
    image = "ghcr.io/reactive-resume/reactive-resume:v6";
    environment = {
      PORT = toString port;
      APP_URL = "https://${domain}";
      DATABASE_URL = "postgresql://${database}@127.0.0.1:${toString config.services.postgresql.settings.port}/${database}";
      TRUSTED_PROXIES = "127.0.0.1";
      FLAG_DISABLE_SIGNUPS = "true";
    };
    environmentFiles = [ config.secretspec.templates."reactive-resume.env".path ];
    volumes = [ "/var/lib/reactive-resume:/app/data" ];
    # Host network reaches the loopback-only PostgreSQL; the firewall keeps the port private.
    extraOptions = [ "--network=host" ];
  };

  systemd.services.podman-reactive-resume = {
    after = [ "postgresql-setup.service" ];
    requires = [ "postgresql-setup.service" ];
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

  my.networking.usedTCPPorts.reactive-resume = port;
}
