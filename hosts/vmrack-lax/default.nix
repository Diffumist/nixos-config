{
  my.hardware.ephemeralBtrfs = {
    device = "/dev/vda";
  };

  my.networking.static = {
    enable = true;
    macAddress = "fa:16:3e:28:cb:41";
    ipv4.prefixLength = 24;
  };

  my.services.sing-box = {
    enable = true;
    domain = "nuttiness-bronzing-april-retorted-reclusive.503418.xyz";
    allowSSH = true;
    allowRanet = true;
  };
  systemd.services.komari-agent.environment.AGENT_MONTH_ROTATE = "14";
}
