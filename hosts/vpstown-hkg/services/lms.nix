{
  helpers,
  pkgs,
  ...
}:
let
  port = 5082;
  # Music libraries are stored in the database: add /persist/var/storage/music in the web UI.
  configFile = pkgs.runCommand "lms.conf" { } ''
    substitute ${pkgs.lms}/share/lms/lms.conf $out \
      --replace-fail 'working-dir = "/var/lms"' 'working-dir = "/var/lib/lms"' \
      --replace-fail 'listen-addr = "0.0.0.0"' 'listen-addr = "127.0.0.1"' \
      --replace-fail 'behind-reverse-proxy = false' 'behind-reverse-proxy = true'
  '';
in
{
  systemd.services.lms = helpers.systemd.mkService {
    description = "Lightweight Music Server";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.lms}/bin/lms ${configFile}";
      DynamicUser = true;
      StateDirectory = "lms";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  systemd.tmpfiles.rules = [
    "d /persist/var/storage/music 0755 root root -"
  ];

  my.services.caddy = {
    enable = true;
    virtualHosts."lms.diffumist.io" = {
      acmeWildcardZone = "diffumist.io";
      ranetOnly = true;
    };
  };
  services.caddy.virtualHosts."lms.diffumist.io".extraConfig = ''
    reverse_proxy 127.0.0.1:${toString port}
  '';

  my.networking.usedTCPPorts.lms = port;
}
