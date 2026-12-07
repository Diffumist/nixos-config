{
  pkgs,
  lib,
  modulesPath,
  ...
}:
let
  sshPort = 22;
in
{
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-base.nix")
    ./boot.nix
  ];

  isoImage = {
    makeEfiBootable = true;
    makeUsbBootable = true;
    volumeID = "NIXOS_ISO";
  };

  networking = {
    hostName = "nixos-installer";
    nftables.enable = true;
    firewall.enable = false;
    networkmanager.enable = true;
  };

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAd5rZ+6wWa8FSfmj9ZQIrpaMpxfsfLmDpatjAqeS+6OUs8K3amsNV1hj/iG6NlSBYz4bIsYH+iMvd+gF6Mv66kliS0R6zxZjaasbyu1Eg80I0FcUYb8eEe+5DBvLTg26fIad0rxv4P7m73c+O/bD2P6vLgdyEABNjIdjEVwxki/bmYP/GvCckgIskl4cmZn2ZWvM2FwY1E6u9xVj1TlvPWBEYxWChxbkGHha9BaLDIqQbaAJIY9Mkm2aDasGT9Y1pWonvpIM8dw9LLTUOC3Sj1wamNkRsnIj/XzvMdEBSZ7jD6W7JH/0GIZo3IOxa4SRRktctxHUP9LoI/oPmcxsOcyLWyP60nG/joLYxv6JEf81vwPcTkZBHUhpn5i4yT1B4mlCGNOIQLo15jF3ZT3fD5RorH+KvXUQuN5kOEJBG9/4vhctabioj8keg9mJNp8K4B9taZJwMDJy8OpJfDhOU3oVuNqAqH9VyoWMDoqF01eJje5Q+8juZ53cGglHBbLwrgGur0jXpLtjVhgs9KGDvvF9+jT3K9s7b4KzoBNZ+LPcmlxZDkBwRj4mBIfmmpsGngpr/HtklwdXBkBthfIjys+q7C0yimS6/TojWWWHYpQn3Fh3ZGIB5FVDbOniSU1dXZ7vuU1u3lucp+ZCrEFA1MrDM30ViAg0PJvNPJJ7/n+OdENjWhuuJiX6C5Il5H6N+fRbHk1MWtpMoRjooBWTeVoZOFGsvzQnSv6ZzOEQ1mmcby5xlwRIp3BGk3h8mVq35x0gc3rnSz4j47YwaMC6DASM84drvTYu3MjR8tWcg8AJfDfdgA6nIRBBK+/W5y3GO3Ks1PbXF5rEh2kDUXLJKa1V4WIs6Vth2HrqXaA/hc0M8q50aJLMeo4rs8bD7+FVx55i8HYSV2UmdsWOqVSIq7X8edWWheGRXeBmhX9EcnrqQvrOW8qPyDQGk8TMGrSpXOSjfGi58cZHQGxuanPHZw0zT1FZDTTX6e5RFNXlHY7NrSu+WcFayWBe7ltxhYqo0JMzBMzfsiYT9ir9K7eMnzSIhcic0pFxkqbNCIshnkrplHGwT90MuAwtqw+qzmCCglMvPT4p/cQh8+8SScIdNRU3GZiIRHcxJt0tP/e6VgwokCW2uI7sZ8mhRNORWEnYKb/+UvwyStwAU4xKoRkjUhlWxEroNC/gAhTCmJicyeT81trcrH279MwOHsdCDlzZ1kyDEqB2yDrBs071iz1Xipi8sle1X2KV7N3ont/yMlKdXPusHe+xpQNuLr+kAmsP5xuH68iTvwIaVZK3LJcON1BPJ/mMMOBTblkpBnjhT8IHzoBJ5IH9aNoLjsPKz1bieh3BYRjqRae5Ao6J5zKsc5XEFpxqgX/0FFlmR0MmWniUUga5G5h92BmkpsQ5trolZC+WxDxHQJtyj768ONPvRyhZehiLUxLx7Ryi42vMd+lDbfICENbJqAOOQDJ+yRwiJ55DTqD0Wtimz+e6jvJxYacv5eeKWMFXZzgrWvtcgpOGWbN+CZTLy2UUHF3UJzu7Dg5WnKWlRmY0vHT6XLOf8KmsanXgbFhyEeOQd0F4lmPnHFhPb6r2e8zEQd8OawPc+Z75rVdgUBOC9r5bxtwLhljPA0TvByPfz9qjVWn9gFXyi0ZE1Ya3YCsR5HPkcXW8QV2tApXnt8LogHuYdWXWW3KzUn16u6HSACTWPnMfdO+7ca7dGMLm9T9Y9E18TvrBJsgzpsqrWo3r/23E3y6DtjyuKwieT2BMmfSt732/1SjwpPD1Dk0siDWJeeeDz3mKv noname"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB5+ekQWrbKupUzdeLcawo2BxqmW8MDLpocNpUBVItle noname"
  ];

  services.openssh = {
    enable = true;
    ports = [ sshPort ];
    settings.PasswordAuthentication = false;
  };

  i18n = {
    defaultLocale = "en_US.UTF-8";
    supportedLocales = [
      "en_US.UTF-8/UTF-8"
    ];
  };

  environment.systemPackages = with pkgs; [
    fd
    bat
    eza
    duf
    age
    sops
    dua
    btop
    disko
    helix
  ];

  services.openssh.settings.PermitRootLogin = lib.mkForce "yes";
  security.sudo.wheelNeedsPassword = lib.mkForce false;

  nix = {
    channel.enable = true;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
        "auto-allocate-uids"
        "cgroups"
      ];
      auto-allocate-uids = true;
      warn-dirty = false;
      auto-optimise-store = true;
    };
  };

  documentation.doc.enable = false;

  my.networking.usedTCPPorts.openssh = sshPort;

}
