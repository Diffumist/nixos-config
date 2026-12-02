{
  config,
  inputs,
  lib,
  modulesPath,
  pkgs,
  self,
  ...
}:
{
  imports = [
    ../common/kernel.nix
    ../common/nixconfig.nix
    ../common/services/ranet.nix
    ../common/services/reaction.nix
    ../common/services/sshd.nix
    (modulesPath + "/profiles/qemu-guest.nix")
    "${self}/modules/system/nixos-init.nix"
    "${self}/modules/system/service-harden.nix"
    "${self}/modules/system/sops.nix"
  ];

  my.hardware.ephemeralBtrfs.enable = lib.mkDefault true;

  sops = {
    age.sshKeyPaths = lib.mkDefault [ "/persist/etc/ssh/ssh_host_ed25519_key" ];
    secrets.user_passwd_hash = {
      sopsFile = "${inputs.nixos-secrets}/profiles/common/secrets/server.yaml";
      neededForUsers = true;
    };
  };

  environment.systemPackages = with pkgs; [
    duf
    btop
    netfit
    binutils
    dnsutils
    man-pages
    microfetch
    wireguard-tools
  ];

  time.timeZone = lib.mkDefault "Asia/Shanghai";

  i18n = {
    defaultLocale = "en_US.UTF-8";
    supportedLocales = [ "en_US.UTF-8/UTF-8" ];
  };

  networking = {
    nftables.enable = true;
    useNetworkd = true;
    networkmanager.enable = false;
  };
  systemd.network.wait-online.enable = false;

  users.users.root.hashedPasswordFile = config.sops.secrets.user_passwd_hash.path;

  security.sudo.enable = lib.mkDefault false;

  programs = {
    nexttrace.enable = true;
    command-not-found.enable = false;
    bash = {
      enable = true;
      shellInit = ''
        if [[ $- == *i* ]]; then
          enable -f ${pkgs.flyline}/lib/bash/libflyline.so flyline
        fi
      '';
    };
  };
}
