{ config, ... }:
let
  keyArgs = [
    "-k"
    "_"
  ];
  tcpPorts = {
    rustdesk-nat = 21115;
    rustdesk-signal = 21116;
    rustdesk-relay = 21117;
    rustdesk-signal-ws = 21118;
    rustdesk-relay-ws = 21119;
  };
in
{
  services.rustdesk-server = {
    enable = true;
    # The module always emits --relay-servers. Pass an empty argument for a co-located relay.
    signal.relayHosts = [ "''" ];
    signal.extraArgs = keyArgs;
    relay.extraArgs = keyArgs;
  };

  my.systemd.harden = [
    "rustdesk-signal"
    "rustdesk-relay"
  ];

  systemd.services.rustdesk-signal = {
    environment.HOME = "/var/lib/rustdesk";
    serviceConfig.RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      # hbbs reads the MAC address to generate its local ID.
      "AF_NETLINK"
    ];
  };

  networking.firewall.interfaces.${config.services.tailscale.interfaceName} = {
    allowedTCPPorts = builtins.attrValues tcpPorts;
    allowedUDPPorts = [ tcpPorts.rustdesk-signal ];
  };

  my.networking = {
    usedTCPPorts = tcpPorts;
    usedUDPPorts.rustdesk-signal = tcpPorts.rustdesk-signal;
  };
}
