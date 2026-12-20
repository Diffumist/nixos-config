{
  config,
  helpers,
  hostName,
  pkgs,
  ...
}:
let
  domain = "booru.503418.xyz";
  port = 8455;
  address = config.my.services.ranet.nodes.${hostName}.ipv4;
  initialConfig = pkgs.writeText "monbooru.toml" ''
    default_gallery = "favorites"

    [[galleries]]
    name = "favorites"
    gallery_path = "/var/lib/dufs"

    [paths]
    data_path = "/var/lib/monbooru/data"
    model_path = "/var/lib/monbooru/models"

    [schedule]
    run_auto_taggers = true
  '';
in
{
  systemd.services.monbooru = helpers.systemd.mkService {
    description = "Monbooru gallery for Twitter likes and Pixiv bookmarks";
    wantedBy = [ "multi-user.target" ];
    after = [ "ranet-ready.service" ];
    wants = [ "ranet-ready.service" ];
    path = [ pkgs.ffmpeg-headless ];
    environment = {
      MONBOORU_SERVER_BIND_ADDRESS = "${address}:${toString port}";
      MONBOORU_SERVER_BASE_URL = "https://${domain}";
      GOMEMLIMIT = "512MiB";
    };
    preStart = ''
      if [ ! -e monbooru.toml ]; then
        install -m 0600 ${initialConfig} monbooru.toml
      fi
    '';
    serviceConfig = {
      DynamicUser = true;
      User = "dufs";
      StateDirectory = [
        "dufs"
        "monbooru"
      ];
      WorkingDirectory = "/var/lib/monbooru";
      UMask = "0027";
      ExecStart = "${pkgs.monbooru}/bin/monbooru";
      Restart = "on-failure";
      RestartSec = "5s";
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
    reverse_proxy ${address}:${toString port}
  '';

  networking.firewall.extraInputRules = ''
    iifname "ranet-*" ip saddr 10.203.0.0/24 ip daddr ${address} tcp dport ${toString port} accept
  '';
  my.networking.usedTCPPorts.monbooru = port;
}
