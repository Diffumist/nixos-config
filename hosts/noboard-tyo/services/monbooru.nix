{
  config,
  helpers,
  hostName,
  pkgs,
  ...
}:
let
  port = 8455;
  address = config.my.services.ranet.nodes.${hostName}.ipv4;
  initialConfig = pkgs.writeText "monbooru.toml" ''
    default_gallery = "favorites"

    [[galleries]]
    name = "favorites"
    gallery_path = "/gallery"

    [paths]
    data_path = "/var/lib/monbooru/data"
    model_path = "/var/lib/monbooru/models"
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
      MONBOORU_SERVER_BASE_URL = "http://${address}:${toString port}";
      GOMEMLIMIT = "512MiB";
    };
    preStart = ''
      if [ ! -e monbooru.toml ]; then
        install -m 0600 ${initialConfig} monbooru.toml
      fi
    '';
    serviceConfig = {
      DynamicUser = true;
      StateDirectory = "monbooru";
      WorkingDirectory = "/var/lib/monbooru";
      # Dufs uses id-mapped storage. Its files belong to nobody:nogroup on the host.
      SupplementaryGroups = [ "nogroup" ];
      BindReadOnlyPaths = [
        "/var/lib/private/dufs/twitter:/gallery/twitter"
        "/var/lib/private/dufs/pixiv:/gallery/pixiv"
      ];
      ExecStart = "${pkgs.monbooru}/bin/monbooru";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  networking.firewall.extraInputRules = ''
    iifname "ranet-*" ip saddr 10.203.0.0/24 ip daddr ${address} tcp dport ${toString port} accept
  '';
  my.networking.usedTCPPorts.monbooru = port;
}
