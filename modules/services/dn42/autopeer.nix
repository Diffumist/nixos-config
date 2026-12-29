{
  config,
  hostName,
  inputs,
  lib,
  ...
}:
let
  cfg = config.my.services.dn42.autopeer;
  dn42 = config.my.services.dn42;
  ranet = config.my.services.ranet.nodes;
  port = 4801;
  frontend = ranet.${cfg.frontend}.ipv6;
in
{
  options.my.services.dn42.autopeer = {
    enable = lib.mkEnableOption "the autopeer agent for runtime DN42 peers";

    frontend = lib.mkOption {
      type = lib.types.str;
      description = "Host name of the autopeer frontend, a member of the management mesh.";
    };
  };

  config = lib.mkIf cfg.enable {
    secretspec = {
      enable = true;
      secrets.autopeer_agent_token = {
        description = "Autopeer agent shared token";
        providers = lib.mkDefault [ "sops-common" ];
        restartUnits = [ "autopeer-agent.service" ];
      };
    };

    services.autopeer.agent = {
      enable = true;
      settings = {
        listen = "[${ranet.${hostName}.ipv6}]:${toString port}";
        allow = [ frontend ];
        link_local = "fe80::642";
        bird_template = dn42.peerBird.protocol {
          interface = "@IFACE@";
          peerLinkLocal = "@NEIGHBOR@";
          asn = "@ASN@";
        };
        lg_resolver = "fd42:d42:d42:54::1";
        # Block looking-glass probes to ranet, which lives in fd00::/8 but routes via main.
        lg_deny = [ "fd42:203::/64" ];
      };
      tokenFile = config.secretspec.secrets.autopeer_agent_token.path;
      privateKeyFile = config.secretspec.secrets.dn42_wg_private_key.path;
      # Retire runtime autopeer tunnels once their merged peer file is active.
      declared = lib.filter (lib.hasPrefix "wg-as") (
        lib.mapAttrsToList (_: peer: peer.interface) dn42.peers
      );
    };

    # peer.nix skips filters when dn42.peers is empty, but runtime peers still need them.
    services.bird.config = lib.mkIf (dn42.peers == { }) (lib.mkAfter dn42.peerBird.filters);

    my.systemd.harden = [
      "autopeer-agent"
      "autopeer-lg"
    ];
    systemd.services.autopeer-agent = {
      after = [ "ranet-ready.service" ];
      wants = [ "ranet-ready.service" ];
    };
    # Looking-glass ping drops privileges via capset/setuid (denied by @privileged).
    systemd.services.autopeer-lg.serviceConfig.SystemCallFilter = [
      "@system-service"
      "~@clock @cpu-emulation @debug @module @mount @obsolete @privileged @raw-io @reboot @swap"
      "capset setuid"
    ];

    networking.firewall.extraInputRules = ''
      ip6 saddr ${frontend} tcp dport ${toString port} accept
    '';
    my.networking.usedTCPPorts.autopeer-agent = port;
  };
}
