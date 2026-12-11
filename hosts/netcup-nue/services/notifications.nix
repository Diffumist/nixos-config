{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  barkDomain = "bark.diffumist.me";
  barkPort = 8090;
  ntfyDomain = "ntfy.diffumist.me";
  ntfyPort = 2586;
in
{
  secretspec = {
    enable = true;
    providers.sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
    secrets = {
      "ntfy/auth_users" = {
        description = "ntfy declarative user table (bcrypt hashes)";
        providers = [ "sops-ntfy" ];
      };
      "ntfy/admin_token" = {
        description = "ntfy admin access token for diffumist";
        providers = [ "sops-ntfy" ];
      };
      "ntfy/bub_token" = {
        description = "ntfy read-only access token for bub (in-*)";
        providers = [ "sops-ntfy" ];
      };
      "ntfy/in_pub_token" = {
        description = "ntfy write-only access token for in-* topics";
        providers = [ "sops-ntfy" ];
      };
    };
    templates."ntfy-sh.env" = {
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = [ "ntfy-sh.service" ];
      content = ''
        NTFY_AUTH_USERS=${config.secretspec.placeholder."ntfy/auth_users"}
        NTFY_AUTH_TOKENS=${
          lib.concatStringsSep "," [
            "diffumist:${config.secretspec.placeholder."ntfy/admin_token"}:admin"
            "bub:${config.secretspec.placeholder."ntfy/bub_token"}:bub"
            "in-pub:${config.secretspec.placeholder."ntfy/in_pub_token"}:in-pub"
          ]
        }
      '';
    };
  };

  my.services.caddy = {
    enable = true;
    virtualHosts = {
      ${barkDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
      };
      ${ntfyDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
        reaction = {
          enable = true;
          name = "ntfy-caddy";
          statuses = [
            401
            403
          ];
          retry = 20;
        };
      };
    };
  };
  services.caddy.virtualHosts = {
    ${barkDomain}.extraConfig = ''
      reverse_proxy 127.0.0.1:${toString barkPort}
    '';
    ${ntfyDomain}.extraConfig = ''
      reverse_proxy 127.0.0.1:${toString ntfyPort}
    '';
  };

  systemd.services.bark-server = helpers.systemd.mkService {
    confinement.enable = true;
    description = "Bark push notification server";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      DynamicUser = true;
      StateDirectory = "bark-server";
      StateDirectoryMode = "0700";
      ExecStart = "${lib.getExe pkgs.bark-server} --addr 127.0.0.1:${toString barkPort} --data /var/lib/bark-server";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  services.ntfy-sh = {
    enable = true;
    environmentFile = config.secretspec.templates."ntfy-sh.env".path;
    settings = {
      web-root = "disable";
      base-url = "https://${ntfyDomain}";
      listen-http = "127.0.0.1:${toString ntfyPort}";
      cache-file = "/var/lib/ntfy-sh/cache.db";
      cache-duration = "24h";
      attachment-cache-dir = "/var/lib/ntfy-sh/attachments";
      attachment-total-size-limit = "1G";
      attachment-file-size-limit = "15M";
      attachment-expiry-duration = "24h";
      auth-file = "/var/lib/ntfy-sh/auth.db";
      auth-default-access = "deny-all";
      auth-access = [
        "bub:in-*:ro"
        "in-pub:in-*:wo"
      ];
      enable-login = true;
      upstream-base-url = "https://ntfy.sh";
      behind-proxy = true;
      proxy-trusted-hosts = "127.0.0.1/8,::1";
    };
  };

  my.systemd.harden = [ "ntfy-sh" ];
  systemd.services.ntfy-sh.confinement.enable = true;

  my.networking.usedTCPPorts = {
    bark = barkPort;
    ntfy = ntfyPort;
  };
}
