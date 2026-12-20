{
  imports = [
    ./boot.nix
    ./services/knot.nix
    ./services/flap-damping.nix
    ./services/phantun.nix
    ./services/ranet-n1.nix
    ./services/twitter-likes.nix
    ./services/pixiv-bookmarks.nix
    ./services/sync-notify.nix
    ./services/monbooru.nix
  ];
  my.networking.static = {
    enable = true;
    macAddress = "bc:24:11:f0:69:6b";
    ipv4.prefixLength = 24;
    ipv6 = {
      enable = true;
      acceptRA = false;
    };
  };

  my.services.mihomo-server = {
    enable = true;
    domain = "overload-reshoot-aids-silencer.503418.xyz";
    port = 8443;
  };

  my.services.dufs = {
    enable = true;
    domain = "file.diffumist.io";
    acmeWildcardZone = "diffumist.io";
  };

  my.services.dn42.peerThrottle = {
    limitGiB = 21;
    recoverGiB = 14;
  };
}
