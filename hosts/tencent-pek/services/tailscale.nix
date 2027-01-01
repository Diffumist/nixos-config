{ config, ... }:
{
  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  my.networking.ssh.allowedInterfaces = [ config.services.tailscale.interfaceName ];
  my.networking.usedUDPPorts.tailscale = config.services.tailscale.port;
  my.systemd.harden = [ "tailscaled" ];
  systemd.services.tailscaled.serviceConfig = {
    PrivateDevices = false;
    ProcSubset = "all";
    ReadWritePaths = [ "/proc/sys/net/ipv4/conf/all/src_valid_mark" ];
    CapabilityBoundingSet = [
      "CAP_NET_ADMIN"
      "CAP_NET_RAW"
    ];
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
    ];
  };
}
