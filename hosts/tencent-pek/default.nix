{
  imports = [
    ./services/derper.nix
    ./services/tailscale.nix
    ./services/teamspeak3.nix
  ];

  nix.settings.substituters = [ "https://mirror.sjtu.edu.cn/nix-channels/store" ];

  my.hardware.ephemeralBtrfs = {
    device = "/dev/vda";
  };

  my.networking.static = {
    enable = true;
    macAddress = "52:54:00:93:1f:62";
    ipv4.prefixLength = 22;
    ipv6 = {
      enable = true;
      prefixLength = 128;
      gatewayOnLink = true;
    };
    dns = [
      "223.5.5.5"
      "223.6.6.6"
      "2400:3200::1"
      "2400:3200:baba::1"
    ];
  };
}
