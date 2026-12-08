{
  config,
  inputs,
  ...
}:
let
  domain = "bt.503418.xyz";
  downloadDir = "/persist/var/storage/transmission";
  peerPort = 4240;
  rpcPort = 9091;
in
{
  secretspec = {
    enable = true;
    providers.sops-transmission = "sops:../nixos-secrets/hosts/liteserver-ams/services/transmission.yaml";
    secrets.transmission_rpc_password = {
      description = "Transmission RPC password";
      providers = [ "sops-transmission" ];
    };
    templates."transmission-credentials.json" = {
      owner = "transmission";
      group = "transmission";
      mode = "0400";
      restartUnits = [ "transmission.service" ];
      content = builtins.toJSON {
        "rpc-password" = config.secretspec.placeholder.transmission_rpc_password;
      };
    };
  };

  services.transmission = {
    enable = true;
    openPeerPorts = true;
    downloadDirPermissions = "0770";
    credentialsFile = config.secretspec.templates."transmission-credentials.json".path;
    settings = {
      "download-dir" = downloadDir;
      "incomplete-dir" = "${downloadDir}/.incomplete";
      "incomplete-dir-enabled" = true;
      "peer-port" = peerPort;
      "peer-port-random-on-start" = false;
      "rpc-authentication-required" = true;
      "rpc-bind-address" = "127.0.0.1";
      "rpc-host-whitelist" = "${domain},localhost,127.0.0.1";
      "rpc-host-whitelist-enabled" = true;
      "rpc-port" = rpcPort;
      "rpc-url" = "/transmission/";
      "rpc-username" = "diffumist";
      "rpc-whitelist" = "127.0.0.1,::1";
      "rpc-whitelist-enabled" = true;
      umask = "002";
    };
  };

  my.systemd.harden = [ "transmission" ];

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
      reaction = {
        enable = true;
        name = "transmission-caddy";
        statuses = [ 401 ];
        retry = 15;
      };
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    @root path /
    redir @root /transmission/web/ 302
    reverse_proxy 127.0.0.1:${toString rpcPort}
  '';

  my.networking = {
    usedTCPPorts = {
      transmission-peer = peerPort;
      transmission-rpc = rpcPort;
    };
    usedUDPPorts.transmission-peer = peerPort;
  };
}
