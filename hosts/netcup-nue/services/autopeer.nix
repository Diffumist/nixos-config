{
  config,
  inputs,
  lib,
  ...
}:
let
  clearnetDomain = "peering.diffumist.me";
  dn42Domain = "peering.diffumist.dn42";
  port = 4800;
  registry = inputs.dn42-registry;
  ranet = config.my.services.ranet.nodes;
in
{
  imports = [ ../../../profiles/common/services/ntfy/publisher.nix ];

  secretspec = {
    enable = true;
    secrets = {
      autopeer_cookie_secret = {
        description = "Autopeer web cookie secret";
        providers = [ "sops-host" ];
        restartUnits = [ "autopeer-web.service" ];
      };
      autopeer_kioubit_client_id = {
        description = "Autopeer Kioubit OIDC client ID";
        providers = [ "sops-host" ];
        restartUnits = [ "autopeer-web.service" ];
      };
      autopeer_kioubit_client_secret = {
        description = "Autopeer Kioubit OIDC client secret";
        providers = [ "sops-host" ];
        restartUnits = [ "autopeer-web.service" ];
      };
      autopeer_forgejo_token = {
        description = "Autopeer Forgejo API token";
        providers = [ "sops-host" ];
        restartUnits = [ "autopeer-web.service" ];
      };
      autopeer_hook_token = {
        description = "Autopeer webhook token";
        providers = [ "sops-host" ];
        restartUnits = [ "autopeer-web.service" ];
      };
      autopeer_agent_token = {
        description = "Autopeer agent shared token";
        providers = lib.mkDefault [ "sops-common" ];
        restartUnits = [ "autopeer-web.service" ];
      };
    };
  };

  services.autopeer.web = {
    enable = true;
    settings = {
      listen = "127.0.0.1:${toString port}";
      asn = 4242420642;
      link_local = "fe80::642";
      domain = clearnetDomain;
      kioubit_aliases = [ dn42Domain ];
      registry = "${registry}";
      registry_rev = registry.rev;
      registry_time = registry.lastModified;
      flapalerted = "https://flap-dn42.diffumist.me";
      forgejo = {
        url = "https://git.418.cat";
        repo = "DiftLab/nixos-config";
        dir = "profiles/common/services/peers";
      };
      notify = {
        url = "http://127.0.0.1:2586";
        body = {
          topic = "in-net";
          title = "{{title}}";
          message = "{{message}}";
          priority = 4;
          tags = [
            "dn42"
            "autopeer"
          ];
        };
      };
      nodes = lib.mapAttrsToList (
        name: node:
        let
          manual = !(node.autopeer or true);
          agentHost = if ranet ? ${node.hostName} then ranet.${node.hostName}.ipv6 else node.ipv6;
        in
        {
          inherit name manual;
          inherit (node)
            id
            location
            provider
            capacity
            ;
          agent = "http://[${agentHost}]:4801";
        }
        // lib.optionalAttrs (!manual) {
          inherit (node) endpoint;
          public_key = node.publicKey;
        }
      ) (import ../../../profiles/common/services/dn42-nodes.nix);
    };
    secretFile = config.secretspec.secrets.autopeer_cookie_secret.path;
    agentTokenFile = config.secretspec.secrets.autopeer_agent_token.path;
    kioubit = {
      clientIdFile = config.secretspec.secrets.autopeer_kioubit_client_id.path;
      clientSecretFile = config.secretspec.secrets.autopeer_kioubit_client_secret.path;
    };
    forgejoTokenFile = config.secretspec.secrets.autopeer_forgejo_token.path;
    hookTokenFile = config.secretspec.secrets.autopeer_hook_token.path;
    notifySecretFile = config.secretspec.secrets."ntfy/in_pub_token".path;
  };

  my.systemd.harden = [ "autopeer-web" ];

  my.services.caddy = {
    enable = true;
    virtualHosts = {
      ${clearnetDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
      };
      ${dn42Domain} = { };
    };
  };
  services.caddy.virtualHosts = {
    ${clearnetDomain}.extraConfig = ''
      reverse_proxy 127.0.0.1:${toString port}
    '';
    ${dn42Domain}.extraConfig = ''
      tls {
        issuer acme {
          dir https://acme.burble.dn42/v1/dn42/acme/directory
          email services@diffumist.me
        }
      }
      reverse_proxy 127.0.0.1:${toString port}
    '';
  };

  my.services.dn42.mesh.extraInputRules = ''
    tcp dport { 80, 443 } accept
    udp dport 443 accept
  '';

  my.networking.usedTCPPorts.autopeer = port;
}
