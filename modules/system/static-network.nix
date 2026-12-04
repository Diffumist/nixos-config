{
  config,
  helpers,
  lib,
  ...
}:
let
  cfg = config.my.networking.static;
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
  renderedNetwork = helpers.network.renderStaticNetwork {
    settings = cfg;
    placeholder = secret: config.secretspec.placeholder.${secret};
  };
in
{
  options.my.networking.static = {
    enable = mkEnableOption "SOPS-rendered static systemd-networkd configuration";

    macAddress = mkOption {
      type = types.strMatching "([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}";
      description = "Permanent MAC address of the interface to match";
    };

    ipv4 = {
      addressSecret = mkOption {
        type = types.str;
        default = "ipv4_address";
      };
      gatewaySecret = mkOption {
        type = types.str;
        default = "ipv4_gateway";
      };
      prefixLength = mkOption {
        type = types.ints.between 0 32;
      };
      gatewayOnLink = mkOption {
        type = types.bool;
        default = false;
      };
    };

    ipv6 = {
      enable = mkEnableOption "static IPv6 configuration";
      addressSecret = mkOption {
        type = types.str;
        default = "ipv6_address";
      };
      extraAddressSecrets = mkOption {
        type = types.listOf types.str;
        default = [ ];
      };
      gatewaySecret = mkOption {
        type = types.str;
        default = "ipv6_gateway";
      };
      prefixLength = mkOption {
        type = types.ints.between 0 128;
        default = 64;
      };
      acceptRA = mkOption {
        type = types.nullOr types.bool;
        default = null;
      };
      gatewayOnLink = mkOption {
        type = types.bool;
        default = false;
      };
    };

    dns = mkOption {
      type = types.listOf types.str;
      default = [
        "1.0.0.1"
        "8.8.4.4"
        "2606:4700:4700::1001"
        "2001:4860:4860::8844"
      ];
    };
  };

  config = mkIf cfg.enable {
    secretspec = {
      enable = true;
      secrets = lib.genAttrs renderedNetwork.secretNames (name: {
        description = "Static network ${name}";
        providers = [ "sops-host" ];
      });
      templates."10-lan.network" = {
        path = "/etc/systemd/network/10-lan.network";
        owner = "systemd-network";
        restartUnits = [ "systemd-networkd.service" ];
        content = renderedNetwork.text;
      };
    };
  };
}
