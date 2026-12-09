{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  port = 7659;
  ranet = config.my.services.ranet.nodes.${hostName};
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
    after = [
      "network-online.target"
      "ranet-ready.service"
    ];
    wants = [
      "network-online.target"
      "ranet-ready.service"
    ];
    environment = {
      KIKOTO_HTTP_ADDR = "[::]:${toString port}";
      KIKOTO_DB_PATH = "/var/lib/kikoto/kikoto.db";
      KIKOTO_DATA_ROOT = dataDir;
      KIKOTO_RECORD_ROOT = recordDir;
      KIKOTO_CACHE_ROOT = cacheDir;
      KIKOTO_MODE = "production";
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

  networking.firewall.extraInputRules = ''
    iifname "ranet-*" ip saddr 10.203.0.0/24 ip daddr ${ranet.ipv4} tcp dport ${toString port} accept
    iifname "ranet-*" ip6 saddr fd42:203::/64 ip6 daddr ${ranet.ipv6} tcp dport ${toString port} accept
  '';

  my.networking.usedTCPPorts.kikoto = port;
}
