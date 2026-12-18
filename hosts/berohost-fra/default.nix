{
  imports = [
    ./services/forgejo-runner.nix
    ./services/monworker.nix
  ];

  my.hardware.ephemeralBtrfs = {
    device = "/dev/sda";
  };

  my.networking.static = {
    enable = true;
    macAddress = "4e:65:07:09:f5:81";
    ipv4.prefixLength = 24;
    ipv6 = {
      enable = true;
    };
  };
}
