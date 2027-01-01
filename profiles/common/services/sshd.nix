{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.networking.ssh;
  sshPort = 22;
  moshPorts = lib.range 60000 61000;
  allowlistNft = config.secretspec.templates."ssh-allowlist.nft".path;
  trustedIfaces = [ "lo" ] ++ cfg.allowedInterfaces;
  trustedIfaceMatch =
    if builtins.length trustedIfaces == 1 then
      ''iifname "lo"''
    else
      "iifname { ${lib.concatMapStringsSep ", " (i: ''"${i}"'') trustedIfaces} }";
  allowedIfaceInputRules = lib.concatMapStrings (iface: ''
    iifname "${iface}" tcp dport ${toString sshPort} ct state new accept
  '') cfg.allowedInterfaces;
in
{
  options.my.networking.ssh.allowedInterfaces = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Additional interfaces allowed to connect to SSH without matching the public IPv4 allowlist.";
  };

  config = {
    users.users.root.openssh.authorizedKeys.keys = [
      "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAd5rZ+6wWa8FSfmj9ZQIrpaMpxfsfLmDpatjAqeS+6OUs8K3amsNV1hj/iG6NlSBYz4bIsYH+iMvd+gF6Mv66kliS0R6zxZjaasbyu1Eg80I0FcUYb8eEe+5DBvLTg26fIad0rxv4P7m73c+O/bD2P6vLgdyEABNjIdjEVwxki/bmYP/GvCckgIskl4cmZn2ZWvM2FwY1E6u9xVj1TlvPWBEYxWChxbkGHha9BaLDIqQbaAJIY9Mkm2aDasGT9Y1pWonvpIM8dw9LLTUOC3Sj1wamNkRsnIj/XzvMdEBSZ7jD6W7JH/0GIZo3IOxa4SRRktctxHUP9LoI/oPmcxsOcyLWyP60nG/joLYxv6JEf81vwPcTkZBHUhpn5i4yT1B4mlCGNOIQLo15jF3ZT3fD5RorH+KvXUQuN5kOEJBG9/4vhctabioj8keg9mJNp8K4B9taZJwMDJy8OpJfDhOU3oVuNqAqH9VyoWMDoqF01eJje5Q+8juZ53cGglHBbLwrgGur0jXpLtjVhgs9KGDvvF9+jT3K9s7b4KzoBNZ+LPcmlxZDkBwRj4mBIfmmpsGngpr/HtklwdXBkBthfIjys+q7C0yimS6/TojWWWHYpQn3Fh3ZGIB5FVDbOniSU1dXZ7vuU1u3lucp+ZCrEFA1MrDM30ViAg0PJvNPJJ7/n+OdENjWhuuJiX6C5Il5H6N+fRbHk1MWtpMoRjooBWTeVoZOFGsvzQnSv6ZzOEQ1mmcby5xlwRIp3BGk3h8mVq35x0gc3rnSz4j47YwaMC6DASM84drvTYu3MjR8tWcg8AJfDfdgA6nIRBBK+/W5y3GO3Ks1PbXF5rEh2kDUXLJKa1V4WIs6Vth2HrqXaA/hc0M8q50aJLMeo4rs8bD7+FVx55i8HYSV2UmdsWOqVSIq7X8edWWheGRXeBmhX9EcnrqQvrOW8qPyDQGk8TMGrSpXOSjfGi58cZHQGxuanPHZw0zT1FZDTTX6e5RFNXlHY7NrSu+WcFayWBe7ltxhYqo0JMzBMzfsiYT9ir9K7eMnzSIhcic0pFxkqbNCIshnkrplHGwT90MuAwtqw+qzmCCglMvPT4p/cQh8+8SScIdNRU3GZiIRHcxJt0tP/e6VgwokCW2uI7sZ8mhRNORWEnYKb/+UvwyStwAU4xKoRkjUhlWxEroNC/gAhTCmJicyeT81trcrH279MwOHsdCDlzZ1kyDEqB2yDrBs071iz1Xipi8sle1X2KV7N3ont/yMlKdXPusHe+xpQNuLr+kAmsP5xuH68iTvwIaVZK3LJcON1BPJ/mMMOBTblkpBnjhT8IHzoBJ5IH9aNoLjsPKz1bieh3BYRjqRae5Ao6J5zKsc5XEFpxqgX/0FFlmR0MmWniUUga5G5h92BmkpsQ5trolZC+WxDxHQJtyj768ONPvRyhZehiLUxLx7Ryi42vMd+lDbfICENbJqAOOQDJ+yRwiJ55DTqD0Wtimz+e6jvJxYacv5eeKWMFXZzgrWvtcgpOGWbN+CZTLy2UUHF3UJzu7Dg5WnKWlRmY0vHT6XLOf8KmsanXgbFhyEeOQd0F4lmPnHFhPb6r2e8zEQd8OawPc+Z75rVdgUBOC9r5bxtwLhljPA0TvByPfz9qjVWn9gFXyi0ZE1Ya3YCsR5HPkcXW8QV2tApXnt8LogHuYdWXWW3KzUn16u6HSACTWPnMfdO+7ca7dGMLm9T9Y9E18TvrBJsgzpsqrWo3r/23E3y6DtjyuKwieT2BMmfSt732/1SjwpPD1Dk0siDWJeeeDz3mKv noname"
    ];

    secretspec = {
      enable = true;
      secrets.ssh_allowed_v4 = {
        description = "Comma-separated IPv4 addresses allowed to connect to SSH";
        providers = [ "sops-common" ];
      };
      templates."ssh-allowlist.nft" = {
        mode = "0400";
        restartUnits = [ "ssh-allowlist.service" ];
        content = ''
          table inet ssh_allowlist
          delete table inet ssh_allowlist
          table inet ssh_allowlist {
            set allow_v4 {
              type ipv4_addr;
              flags interval;
              elements = { ${config.secretspec.placeholder.ssh_allowed_v4} }
            }
            chain input {
              type filter hook input priority filter + 1; policy accept;
              ${trustedIfaceMatch} accept
              tcp dport ${toString sshPort} ct state new ip saddr != @allow_v4 drop
            }
          }
        '';
      };
    };

    systemd.services.ssh-allowlist = {
      description = "Load SSH IPv4 allowlist into nftables";
      wantedBy = [ "multi-user.target" ];
      after = [ "nftables.service" ];
      wants = [ "nftables.service" ];
      before = [ "sshd.service" ];
      unitConfig.ConditionCapability = "CAP_NET_ADMIN";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStartPre = "${pkgs.nftables}/bin/nft -c -f ${allowlistNft}";
        ExecStart = "${pkgs.nftables}/bin/nft -f ${allowlistNft}";
        ExecReload = [
          "${pkgs.nftables}/bin/nft -c -f ${allowlistNft}"
          "${pkgs.nftables}/bin/nft -f ${allowlistNft}"
        ];
        ExecStop = "-${pkgs.nftables}/bin/nft delete table inet ssh_allowlist";
      };
    };

    networking = {
      firewall = {
        enable = true;
        extraInputRules = allowedIfaceInputRules + ''
          tcp dport ${toString sshPort} ct state new meter ssh_meter { ip saddr limit rate 15/minute burst 20 packets } accept
          tcp dport ${toString sshPort} ct state new drop
        '';
      };
    };
    programs.mosh.enable = true;
    services.openssh = {
      enable = true;
      ports = [ sshPort ];
      openFirewall = false;
      hostKeys = [
        {
          path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
          type = "mldsa44-ed25519";
        }
        {
          path = "/etc/ssh/ssh_host_ed25519_key";
          type = "ed25519";
        }
      ];
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitEmptyPasswords = false;
        PermitUserEnvironment = false;
        Compression = false;
        MaxAuthTries = 3;
        LoginGraceTime = 30;
        ClientAliveInterval = 300;
        ClientAliveCountMax = 2;
        HostKeyAlgorithms = "ssh-mldsa44-ed25519,ssh-ed25519";
        KexAlgorithms = [
          "mlkem768x25519-sha256"
          "sntrup761x25519-sha512"
          "sntrup761x25519-sha512@openssh.com"
        ];
        Ciphers = [
          "aes256-gcm@openssh.com"
          "aes128-gcm@openssh.com"
          "chacha20-poly1305@openssh.com"
        ];
        Macs = [
          "hmac-sha2-512-etm@openssh.com"
          "hmac-sha2-256-etm@openssh.com"
          "umac-128-etm@openssh.com"
        ];
        AcceptEnv = [ "SSH_MCP" ];
      };
    };
    my.networking = {
      usedTCPPorts.openssh = sshPort;
      usedUDPPorts = lib.listToAttrs (
        map (port: lib.nameValuePair "mosh/${toString port}" port) moshPorts
      );
    };
  };
}
