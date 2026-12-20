{
  lib,
  pkgs,
  ...
}:
let
  domain = "kikoto.503418.xyz";
  port = 7659;
  storageDir = "/persist/var/storage/kikoto";
  dataDir = "${storageDir}/data";
  recordDir = "${storageDir}/record";
  cacheDir = "/persist/var/cache/kikoto";
in
{
  users.groups.kikoto = { };
  users.users.kikoto = {
    isSystemUser = true;
    group = "kikoto";
    home = "/var/lib/kikoto";
  };

  my.systemd.harden = [ "kikoto" ];

  systemd.tmpfiles.rules = [
    "d ${storageDir} 0750 kikoto kikoto -"
    "d ${dataDir} 0750 kikoto kikoto -"
    "d ${recordDir} 0750 kikoto kikoto -"
    "d /persist/var/cache 0755 root root -"
    "d ${cacheDir} 0700 kikoto kikoto -"
  ];

  systemd.services.kikoto = {
    description = "Kikoto audio library and web player";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    environment = {
      KIKOTO_HTTP_ADDR = "127.0.0.1:${toString port}";
      KIKOTO_DB_PATH = "/var/lib/kikoto/kikoto.db";
      KIKOTO_DATA_ROOT = dataDir;
      KIKOTO_RECORD_ROOT = recordDir;
      KIKOTO_CACHE_ROOT = cacheDir;
      KIKOTO_MODE = "production";
      KIKOTO_SESSION_COOKIE_SECURE = "true";
      KIKOTO_TRUSTED_PROXIES = "127.0.0.1,::1";
    };
    serviceConfig = {
      Type = "simple";
      User = "kikoto";
      Group = "kikoto";
      UMask = "0027";
      StateDirectory = "kikoto";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/kikoto";
      ExecStart = lib.getExe pkgs.kikoto;
      Restart = "on-failure";
      RestartSec = "5s";
      ReadWritePaths = [
        storageDir
        cacheDir
      ];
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

  my.networking.usedTCPPorts.kikoto = port;
}
