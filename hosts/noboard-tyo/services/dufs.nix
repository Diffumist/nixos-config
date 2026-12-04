{
  config,
  helpers,
  pkgs,
  ...
}:
let
  domain = "file.diffumist.io";
  port = 5000;
in
{
  secretspec = {
    enable = true;
    secrets.dufs_password = {
      description = "Dufs web file server password";
      providers = [ "sops-host" ];
    };
    templates."dufs.env" = {
      mode = "0400";
      restartUnits = [ "dufs.service" ];
      content = ''
        DUFS_AUTH=diffumist:${config.secretspec.placeholder.dufs_password}@/:rw
      '';
    };
  };

  systemd.services.dufs = helpers.systemd.mkService {
    confinement.enable = true;
    description = "Dufs file server";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    environment = {
      DUFS_SERVE_PATH = "/var/lib/dufs";
      DUFS_BIND = "127.0.0.1";
      DUFS_PORT = toString port;
      DUFS_ALLOW_UPLOAD = "true";
      DUFS_ALLOW_DELETE = "true";
      DUFS_ALLOW_SEARCH = "true";
      DUFS_ALLOW_ARCHIVE = "true";
      DUFS_ALLOW_HASH = "true";
    };
    serviceConfig = {
      ExecStart = "${pkgs.dufs}/bin/dufs";
      EnvironmentFile = config.secretspec.templates."dufs.env".path;
      DynamicUser = true;
      StateDirectory = "dufs";
      Restart = "on-failure";
      RestartSec = "5s";
      UMask = "0027";
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
        # Dufs enumerates local interfaces through getifaddrs() before binding.
        "AF_NETLINK"
      ];
    };
  };

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      acmeWildcardZone = "diffumist.io";
      reaction = {
        enable = true;
        name = "dufs-caddy";
        statuses = [ 401 ];
        retry = 15;
      };
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';

  my.networking.usedTCPPorts.dufs = port;
}
