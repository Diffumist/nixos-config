{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  derpPort = 8443;
  stunPort = 3478;
in
{
  secretspec.secrets.derp_hostname = {
    description = "tencent-pek public IPv4 for Tailscale DERP TLS certificate";
    providers = [ "sops-host" ];
  };

  systemd.services.tailscale-derper = helpers.systemd.mkService {
    description = "Tailscale DERP & STUN relay server";
    wantedBy = [ "multi-user.target" ];
    wants = [
      "network-online.target"
      "tailscaled.service"
    ];
    after = [
      "network-online.target"
      "tailscaled.service"
    ];
    serviceConfig = {
      Type = "simple";
      DynamicUser = true;
      StateDirectory = "derper";
      LoadCredential = "derp_hostname:${config.secretspec.secrets.derp_hostname.path}";
      ExecStart = pkgs.writeShellScript "tailscale-derper" ''
        hostname="$(tr -d '\r\n' < "$CREDENTIALS_DIRECTORY/derp_hostname")"
        exec ${lib.getExe' pkgs.tailscale.derper "derper"} \
          -a :${toString derpPort} \
          -http-port -1 \
          -stun-port ${toString stunPort} \
          -c /var/lib/derper/derper.key \
          -certmode manual \
          -certdir /var/lib/derper \
          -hostname "$hostname" \
          -home blank \
          -verify-clients
      '';
      Restart = "always";
      RestartSec = "5s";
    };
  };

  networking.firewall = {
    allowedTCPPorts = [ derpPort ];
    allowedUDPPorts = [ stunPort ];
  };

  my.networking = {
    usedTCPPorts.tailscale-derper = derpPort;
    usedUDPPorts.tailscale-derper-stun = stunPort;
  };
}
