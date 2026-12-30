{
  imports = [
    ./services/autopeer.nix
    ./services/dn42-page.nix
    ./services/homepage.nix
    ./services/notifications.nix
    ./services/stalwart.nix
  ];

  my.hardware.ephemeralBtrfs = {
    device = "/dev/vda";
  };

  my.networking.static = {
    enable = true;
    macAddress = "b6:98:d8:83:c7:eb";
    ipv4.prefixLength = 22;
    ipv6 = {
      enable = true;
      acceptRA = false;
      gatewayOnLink = true;
    };
  };
}
