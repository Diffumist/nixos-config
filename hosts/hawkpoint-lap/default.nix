{
  pkgs,
  lib,
  config,
  inputs,
  self,
  ...
}:
let
  sambaNetbiosNamePort = 137;
  sambaNetbiosDatagramPort = 138;
  sambaNetbiosSessionPort = 139;
  sambaPort = 445;
  sunshinePort = config.services.sunshine.settings.port;
in
{
  imports = [
    "${self}/profiles/common/nixconfig.nix"
    "${self}/profiles/common/kernel.nix"
    "${self}/modules/system/nixos-init.nix"
    ./boot.nix
    ./hardware.nix
  ];

  secretspec = {
    enable = true;
    providers.sops-sshosts = "sops:../nixos-secrets/hosts/hawkpoint-lap/home/sshosts.keytab?format=json";
    secrets = {
      user_passwd_hash = {
        description = "Desktop user password hash";
        providers = [ "sops-host" ];
        neededForUsers = true;
      };
      github_access_token = {
        description = "GitHub access token snippet for nix.conf";
        providers = [ "sops-host" ];
        owner = "root";
        group = "wheel";
        mode = "0440";
      };
      nix_netrc = {
        description = "HTTP credentials for private Nix sources";
        providers = [ "sops-host" ];
        owner = "root";
        group = "wheel";
        mode = "0440";
      };
      sshosts = {
        description = "Personal SSH hosts config";
        key = "data";
        providers = [ "sops-sshosts" ];
        owner = "root";
        group = "wheel";
        mode = "0440";
      };
    };
  };
  programs.ssh.extraConfig = ''
    Include ${config.secretspec.secrets.sshosts.path}
  '';
  iets.classic.enable = true;
  nix = {
    channel.enable = false;
    settings.substituters = lib.mkAfter [
      "https://mirrors.ustc.edu.cn/nix-channels/store"
    ];
    settings.builders-use-substitutes = true;
    settings.netrc-file = config.secretspec.secrets.nix_netrc.path;
    settings.extra-substituters = [
      "https://noctalia.cachix.org"
      "https://nix-community.cachix.org"
    ];
    settings.extra-trusted-public-keys = [
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
    extraOptions = ''
      !include ${config.secretspec.secrets.github_access_token.path}
    '';
  };
  networking = {
    nftables.enable = true;
    firewall.enable = false;
    networkmanager = {
      enable = true;
      wifi.backend = "iwd";
    };
    wireless.iwd.settings = {
      PowerSaving = {
        PowerSave = "off";
      };
      Settings = {
        AutoConnect = true;
      };
    };
  };

  time.timeZone = "Asia/Shanghai";

  i18n = {
    defaultLocale = "zh_CN.UTF-8";
    supportedLocales = [
      "zh_CN.UTF-8/UTF-8"
      "en_US.UTF-8/UTF-8"
    ];
  };

  environment.sessionVariables = {
    GOOGLE_DEFAULT_CLIENT_ID = "77185425430.apps.googleusercontent.com";
    GOOGLE_DEFAULT_CLIENT_SECRET = "OTJgUOQcT7lO7GsGZq2G4IlT";
  };

  virtualisation = {
    libvirtd = {
      enable = true;
      qemu = {
        package = pkgs.qemu_kvm;
        swtpm.enable = true;
        vhostUserPackages = [ pkgs.virtiofsd ];
        # libvirt's default seccomp sandbox kills Venera's virglrenderer setpgid call.
        verbatimConfig = ''
          namespaces = []
          seccomp_sandbox = 0
        '';
      };
    };
    podman = {
      enable = true;
      dockerCompat = true;
      dockerSocket.enable = true;
      defaultNetwork.settings.dns_enabled = true;
    };
    oci-containers.backend = "podman";
  };

  fonts = {
    packages = with pkgs; [
      sarasa-gothic
      wqy_microhei
      maple-mono.NF-CN-unhinted
      apple-emoji-font
    ];
    fontDir.enable = true;
    fontconfig = {
      defaultFonts = rec {
        monospace = [ "Maple Mono NF CN" ];
        sansSerif = [ "Sarasa Gothic SC" ];
        serif = sansSerif;
        emoji = [ "Apple Color Emoji" ];
      };
    };
  };
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      addons = with pkgs; [
        (fcitx5-rime.override {
          rimeDataPkgs = [
            rime-data
            nur-xddxdd.rime-ice
            nur-xddxdd.rime-moegirl
            nur-xddxdd.rime-zhwiki
          ];
        })
        libsForQt5.fcitx5-qt
        kdePackages.fcitx5-qt
        fcitx5-gtk
        fcitx5-material-color
      ];
      waylandFrontend = true;
    };
  };
  users.users.diffumist = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "podman"
      "kvm"
      "libvirtd"
      "greeter"
      "storage"
      "networkmanager"
    ];
    hashedPasswordFile = config.secretspec.secrets.user_passwd_hash.path;
    shell = pkgs.fish;
  };
  programs.niri = {
    enable = true;
    package = inputs.niri-nix.packages.${pkgs.stdenv.hostPlatform.system}.niri-unstable;
    useNautilus = false;
  };
  programs.luciole.enable = true;
  programs.noctalia = {
    enable = true;
    recommendedServices.enable = true;
    systemd.enable = true;
  };
  security = {
    polkit.enable = true;
    sudo.enable = false;
    run0 = {
      enable = true;
      sudo-shim.enable = true;
      persistentAuth.enable = true;
    };
  };
  services.displayManager.noctalia-greeter = {
    enable = true;
    settings.keyboard = {
      layout = "us";
      numlock = true;
    };
  };
  xdg.portal = {
    xdgOpenUsePortal = true;
    extraPortals = [ config.programs.luciole.package ];
    config.niri = {
      "org.freedesktop.impl.portal.FileChooser" = [
        "luciole"
        "gtk"
      ];
      "org.freedesktop.impl.portal.Secret" = [ "oo7-portal" ];
    };
  };
  services.gnome.at-spi2-core.enable = true;
  services.gnome.gnome-keyring.enable = false;
  services.gnome.gcr-ssh-agent.enable = true;
  services.oo7.enable = true;
  # oo7-daemon needs org.gnome.keyring.SystemPrompter on non-Plasma desktops (missing from nixpkgs oo7 module).
  services.dbus.packages = [ pkgs.gcr_3 ];
  systemd.paths.oo7-tpm2-unlock = {
    description = "Watch oo7-daemon PAM socket for TPM2 auto-unlock";
    wantedBy = [ "multi-user.target" ];
    pathConfig.PathChanged = "/run/user/1000/oo7-pam.sock";
  };
  systemd.services.oo7-tpm2-unlock = {
    description = "Unlock oo7 keyring via TPM2-encrypted systemd credential";
    unitConfig.ConditionPathExists = [
      "/var/lib/oo7-unlock.cred"
      "/run/user/1000/oo7-pam.sock"
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "diffumist";
      LoadCredentialEncrypted = "oo7-unlock:/var/lib/oo7-unlock.cred";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectSystem = "full";
      ExecStart = pkgs.writers.writePython3 "oo7-tpm2-unlock" { } ''
        import os
        import socket
        import struct
        from pathlib import Path

        cred = Path(os.environ["CREDENTIALS_DIRECTORY"], "oo7-unlock")
        secret = cred.read_bytes().rstrip(b"\r\n")
        user = b"diffumist\x00"
        body = b"\x00" + user + secret
        off = 1 + len(user)
        width = next(w for w in (1, 2, 4, 8) if len(body) + 2 * w < (1 << (8 * w)))
        payload = body + off.to_bytes(width, "little") * 2

        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(5.0)
            s.connect("/run/user/1000/oo7-pam.sock")
            s.sendall(struct.pack("<I", len(payload)) + payload)
            n = struct.unpack("<I", s.recv(4))[0]
            resp = s.recv(n)
            if not resp or resp[0] != 1:
                msg = resp[1:].rstrip(b"\x00").decode("utf-8", "replace")
                raise SystemExit(msg or "oo7 unlock failed")
      '';
    };
  };
  services.envfs.enable = true;
  environment.systemPackages = with pkgs; [
    duf
    xsz
    dua
    lstr
    tokei
    rclone
    binutils
    dnsutils
    pciutils
    dnscontrol
    libarchive
    wl-clipboard
    loupe
    glib
    adw-gtk3
    nwg-look
    seahorse
    resources
    file-roller
    gnome-secrets
    cups-pk-helper
    pinentry-gnome3
    gsettings-desktop-schemas
    papirus-icon-theme
    gnome-text-editor
    gpu-screen-recorder
    xwayland-satellite
  ];

  programs = {
    virt-manager.enable = true;
    nix-ld.enable = true;
    nexttrace.enable = true;
    fish = {
      enable = true;
      useBabelfish = true;
    };
    nh = {
      enable = true;
      flake = "${config.users.users.diffumist.home}/Projects/nixos-config";
    };
    steam = {
      enable = true;
      package = pkgs.steam.override {
        # Waylith searches fixed CJK font paths instead of consulting fontconfig.
        extraPkgs = pkgs: [
          (pkgs.linkFarm "steam-cjk-font-path" [
            {
              name = "share/fonts/truetype/wqy/wqy-microhei.ttc";
              path = "${pkgs.wqy_microhei}/share/fonts/truetype/wqy-microhei.ttc";
            }
          ])
        ];
        extraEnv = {
          HOME = "${config.users.users.diffumist.home}/.local/share/steam_home";
        };
      };
      extest.enable = true;
      protontricks.enable = true;
      extraCompatPackages = with pkgs; [
        proton-ge-bin
      ];
      gamescopeSession.enable = true;
    };
  };
  # systemd.services.rustdesk = {
  #   description = "RustDesk remote desktop";
  #   wantedBy = [ "multi-user.target" ];
  #   after = [
  #     "network.target"
  #     "systemd-user-sessions.service"
  #   ];
  #   # RustDesk launches its unwrapped executable through sudo when entering the user session.
  #   path = [
  #     (pkgs.writeShellScriptBin "sudo" ''
  #       exec ${lib.getExe config.security.run0.sudo-shim.package} \
  #         --preserve-env=GST_PLUGIN_SYSTEM_PATH_1_0,GSETTINGS_SCHEMA_DIR "$@"
  #     '')
  #     config.system.path
  #   ];
  #   environment.GSETTINGS_SCHEMA_DIR =
  #     "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas";
  #   serviceConfig = {
  #     ExecStart = "${lib.getExe pkgs.rustdesk-flutter} --service";
  #     Restart = "on-failure";
  #     RestartSec = 5;
  #   };
  # };
  services.sunshine = {
    enable = true;
    autoStart = false;
    capSysAdmin = true;
    openFirewall = false;
  };
  users.users.mihomo = {
    isSystemUser = true;
    group = "mihomo";
  };
  users.groups.mihomo = { };
  services.mihomo = {
    enable = true;
    package = pkgs.mihomo-ebpf;
    tunMode = false;
    processesInfo = true;
    webui = pkgs.metacubexd;
    configFile = "/var/lib/mihomo.yaml";
  };
  systemd.services.mihomo.serviceConfig = {
    DynamicUser = lib.mkForce false;
    User = "mihomo";
    Group = "mihomo";
    ExecStart = lib.mkForce "${lib.getExe pkgs.mihomo-ebpf} -d /var/lib/mihomo -f \${CREDENTIALS_DIRECTORY}/config.yaml -ext-ui ${pkgs.metacubexd}";
    AmbientCapabilities = lib.mkAfter [
      "CAP_BPF"
      "CAP_DAC_OVERRIDE"
      "CAP_NET_ADMIN"
      "CAP_NET_RAW"
      "CAP_SYS_ADMIN"
    ];
    CapabilityBoundingSet = lib.mkAfter [
      "CAP_BPF"
      "CAP_DAC_OVERRIDE"
      "CAP_NET_ADMIN"
      "CAP_NET_RAW"
      "CAP_SYS_ADMIN"
    ];
    LimitMEMLOCK = "infinity";
    PrivateMounts = lib.mkForce false;
    PrivateUsers = lib.mkForce false;
    ProcSubset = lib.mkForce "all";
    ProtectControlGroups = lib.mkForce false;
    ProtectKernelTunables = lib.mkForce false;
    RestrictAddressFamilies = lib.mkForce "AF_UNIX AF_INET AF_INET6 AF_NETLINK AF_PACKET";
    RestrictNamespaces = lib.mkForce false;
  };
  services.angrr = {
    enable = true;
    settings = {
      profile-policies = {
        system = {
          keep-booted-system = true;
          keep-current-system = true;
          keep-latest-n = 5;
          keep-since = "14d";
          profile-paths = [
            "/nix/var/nix/profiles/system"
          ];
        };
        user = {
          enable = true;
          keep-booted-system = false;
          keep-current-system = false;
          keep-latest-n = 1;
          keep-since = "1d";
          profile-paths = [
            "~/.local/state/nix/profiles/profile"
            "/nix/var/nix/profiles/per-user/root/profile"
          ];
        };
      };
      temporary-root-policies = {
        direnv = {
          path-regex = "/\\.direnv/";
          period = "14d";
        };
        result = {
          path-regex = "/result[^/]*$";
          period = "3d";
        };
      };
    };
  };
  services.samba = {
    enable = true;
    settings = {
      global = {
        "invalid users" = [
          "root"
        ];
        "passwd program" = "/run/wrappers/bin/passwd %u";
        security = "user";
        "hosts allow" = "192.168.0. 127.0.0.1";
        "guest account" = "nobody";
        "map to guest" = "bad user";
        "workgroup" = "WORKGROUP";
        "netbios name" = "hawkpoint-smb";
        "server string" = "NixOS-Samba";
        "smb ports" = "${toString sambaNetbiosSessionPort} ${toString sambaPort}";
      };
      public = {
        browseable = "yes";
        path = "/run/media/diffumist";
        "guest ok" = "no";
        "read only" = "no";
        "create mask" = "0644";
        "directory mask" = "0755";
        "force user" = "diffumist";
      };
    };
  };
  security.pki.certificateFiles = [
    "${pkgs.dn42-cacert}/etc/ssl/certs/dn42-ca.crt"
  ];
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {
      inherit inputs;
    };
    users.diffumist = import ./home;
    sharedModules = [
      inputs.direnv-instant.homeModules.default
      inputs.nix-index-database.homeModules.default
      inputs.niri-nix.homeModules.default
      inputs.noctalia.homeModules.default
    ];
  };

  my.networking = {
    usedTCPPorts = {
      aria2-rpc = config.home-manager.users.diffumist.programs.aria2.settings.rpc-listen-port;
      samba-netbios-session = sambaNetbiosSessionPort;
      samba-smb = sambaPort;
      sunshine-https = sunshinePort - 5;
      sunshine-http = sunshinePort;
      sunshine-web = sunshinePort + 1;
      sunshine-rtsp = sunshinePort + 21;
    };
    usedUDPPorts = {
      samba-netbios-datagram = sambaNetbiosDatagramPort;
      samba-netbios-name = sambaNetbiosNamePort;
      sunshine-video = sunshinePort + 9;
      sunshine-control = sunshinePort + 10;
      sunshine-audio = sunshinePort + 11;
      sunshine-mic = sunshinePort + 13;
      sunshine-rtsp = sunshinePort + 21;
    };
  };
}
