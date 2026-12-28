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
  ];

  my.hardware.ephemeralBtrfs.enable = lib.mkDefault true;
  my.services.crowdsecBlocklist.enable = lib.mkDefault true;
  my.services.komari-agent.enable = lib.mkDefault true;
  my.services.observability.enable = lib.mkDefault true;

  secretspec = {
    enable = true;
    secrets.user_passwd_hash = {
      description = "Root user password hash";
      providers = [ "sops-common" ];
      neededForUsers = true;
    };
  };

  environment.systemPackages = with pkgs; [
    duf
    btop
    binutils
    dnsutils
    man-pages
    microfetch
    wireguard-tools
  ];

  system.activationScripts.system-diff = {
    supportsDryActivation = true;
    text = ''
      if [[ "$NIXOS_ACTION" == dry-activate ]]; then
        ${lib.getExe pkgs.dix} diff /run/current-system "$systemConfig"
      fi
    '';
  };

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

  users.users.root.hashedPasswordFile = config.secretspec.secrets.user_passwd_hash.path;

  security.sudo.enable = lib.mkDefault false;

  programs = {
    nexttrace.enable = true;
    command-not-found.enable = false;
    bash = {
      enable = true;
      shellInit = ''
        if [[ $- == *i* && -z $SSH_MCP ]]; then
          enable -f ${pkgs.flyline}/lib/libflyline.so flyline
        fi
      '';
    };
  };
}
