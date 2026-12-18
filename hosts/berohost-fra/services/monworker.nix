{
  config,
  helpers,
  hostName,
  pkgs,
  ...
}:
let
  port = 8457;
  nodes = config.my.services.ranet.nodes;
  address = nodes.${hostName}.ipv4;
  server = nodes.noboard-tyo.ipv4;
  modelUrl = "https://huggingface.co/noaione/pixai-tagger-v1.0-onnx/resolve/68e8f4f02dd56a5f40c1b7474489fa0f599dec34";
  models = pkgs.linkFarm "monworker-models" {
    "pixai-v1/model.onnx" = pkgs.fetchurl {
      url = "${modelUrl}/model.onnx";
      hash = "sha256-Vj9FdsJmhWDCD0A7lX8OxKe9aiJ12iwqp/gviYrTTlw=";
    };
    "pixai-v1/model.onnx.data" = pkgs.fetchurl {
      url = "${modelUrl}/model.onnx.data";
      hash = "sha256-TeHCWjjR8qIXL7yw0khbXwKgWLbme+3Xu7z99N6TKdw=";
    };
    "pixai-v1/tags.json" = pkgs.fetchurl {
      url = "${modelUrl}/tags.json";
      hash = "sha256-DTTyB4AWeYgI3AZtwgaxj7bOdiL2QkEALs0kFypNoGg=";
    };
  };
in
{
  systemd.services.monworker = helpers.systemd.mkService {
    description = "Monbooru CPU auto-tagger";
    wantedBy = [ "multi-user.target" ];
    after = [ "ranet-ready.service" ];
    wants = [ "ranet-ready.service" ];
    environment = {
      MONWORKER_NAME = hostName;
      MONWORKER_LISTEN = "${address}:${toString port}";
      MONWORKER_MONBOORU_URL = "http://${server}:8455";
      MONWORKER_MODELS = "${models}";
      MONWORKER_THREADS = "4";
    };
    serviceConfig = {
      DynamicUser = true;
      StateDirectory = "monworker";
      WorkingDirectory = "/var/lib/monworker";
      ExecStart = "${pkgs.monworker}/bin/monworker";
      CPUQuota = "400%";
      # ONNX Runtime reads /proc/cpuinfo to detect CPU features.
      ProcSubset = "all";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  networking.firewall.extraInputRules = ''
    iifname "ranet-*" ip saddr ${server} ip daddr ${address} tcp dport ${toString port} accept
  '';
  my.networking.usedTCPPorts.monworker = port;
}
