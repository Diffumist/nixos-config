{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  port = 5244;
  aria2RpcPort = 6800;
  ranet = config.my.services.ranet.nodes.${hostName};
  storageDir = "/persist/var/storage/openlist";
  tempDir = "${storageDir}/temp";
in
{
  secretspec = {
    enable = true;
    providers.sops-openlist = "sops:../nixos-secrets/hosts/liteserver-ams/services/openlist.yaml";
    secrets.aria2_rpc_secret = {
      description = "Aria2 RPC secret for OpenList offline downloads";
      providers = [ "sops-openlist" ];
      restartUnits = [ "aria2.service" ];
    };
  };

  users.groups.openlist = { };
  users.users = {
    openlist = {
      isSystemUser = true;
      group = "openlist";
      extraGroups = [ "transmission" ];
      home = "/var/lib/openlist";
    };
    # Downloaders write into setgid temp subdirs created by OpenList on demand.
    aria2.extraGroups = [ "openlist" ];
    transmission.extraGroups = [ "openlist" ];
  };

  services.aria2 = {
    enable = true;
    openPorts = false;
    rpcSecretFile = config.secretspec.secrets.aria2_rpc_secret.path;
    serviceUMask = "0002";
    settings = {
      rpc-listen-port = aria2RpcPort;
      continue = true;
      max-concurrent-downloads = 5;
      max-connection-per-server = 16;
      split = 16;
    };
  };

  my.systemd.harden = [
    "aria2"
    "openlist"
  ];

  systemd.services.aria2.serviceConfig = {
    ReadWritePaths = [
      "/var/lib/aria2"
      storageDir
    ];
  };

  # Bind the parent dir: OpenList wipes and recreates tempDir on startup.
  systemd.services.transmission.serviceConfig.BindPaths = [ storageDir ];

  systemd.tmpfiles.rules = [
    "d ${storageDir} 2770 openlist openlist -"
    "d ${storageDir}/files 0700 openlist openlist -"
  ];

  systemd.services.openlist = {
    description = "OpenList file list service";
    wantedBy = [ "multi-user.target" ];
    after = [
      "network-online.target"
      "ranet-ready.service"
      "aria2.service"
      "transmission.service"
    ];
    wants = [
      "network-online.target"
      "ranet-ready.service"
    ];
    path = [ pkgs.ffmpeg-headless ];
    environment = {
      OPENLIST_ADDR = "[::]";
      OPENLIST_HTTP_PORT = toString port;
      OPENLIST_TEMP_DIR = tempDir;
      OPENLIST_LOG_ENABLE = "false";
    };
    serviceConfig = {
      Type = "simple";
      User = "openlist";
      Group = "openlist";
      UMask = "0002";
      StateDirectory = "openlist";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/openlist";
      ExecStart = "${lib.getExe pkgs.openlist} server --data /var/lib/openlist --log-std";
      Restart = "on-failure";
      RestartSec = "5s";
      # OpenList reads /proc/meminfo for auto memory limit calculation.
      ProcSubset = "all";
      ReadWritePaths = [
        storageDir
        "/persist/var/storage/transmission"
      ];
    };
  };

  networking.firewall.extraInputRules = ''
    iifname "ranet-*" ip saddr 10.203.0.0/24 ip daddr ${ranet.ipv4} tcp dport ${toString port} accept
    iifname "ranet-*" ip6 saddr fd42:203::/64 ip6 daddr ${ranet.ipv6} tcp dport ${toString port} accept
  '';

  my.networking.usedTCPPorts = {
    openlist = port;
    aria2-rpc = aria2RpcPort;
  };
}
