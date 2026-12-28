{ inputs }:
{
  cloudnium-lax = {
    roles = [
      "server"
      "container"
    ];
    tags = [
      "us"
      "web"
    ];
  };
  dedirock-lax = {
    roles = [
      "server"
      "container"
      "dn42"
    ];
    tags = [
      "us"
      "web"
    ];
  };
  google-east = {
    roles = [
      "server"
      "container"
    ];
    tags = [
      "google"
      "us"
    ];
  };
  google-west = {
    roles = [
      "server"
      "container"
    ];
    tags = [
      "google"
      "us"
    ];
  };
  hawkpoint-lap = {
    roles = [ "desktop" ];
    tags = [ ];
    deploy = false;
    ciBuild = true;
    modules = [
      inputs.home-manager.nixosModules.home-manager
      inputs.gaze.nixosModules.default
      inputs.bootvine.nixosModules.default
      inputs.niri-nix.nixosModules.default
      inputs.noctalia.nixosModules.default
      inputs.luciole.nixosModules.default
      inputs.iets.nixosModules.default
    ];
  };
  hostdzire-sfo = {
    roles = [
      "server"
      "container"
      "dn42"
    ];
    tags = [
      "us"
      "web"
    ];
  };
  liteserver-ams = {
    roles = [
      "server"
      "container"
      "dn42"
    ];
    tags = [
      "eu"
      "web"
    ];
  };
  netcup-mnz = {
    roles = [
      "server"
      "container"
    ];
    tags = [
      "us"
      "web"
    ];
  };
  netcup-nue = {
    roles = [
      "server"
      "container"
      "dn42"
    ];
    tags = [ "eu" ];
  };
  berohost-fra = {
    roles = [
      "server"
      "container"
    ];
    tags = [ "eu" ];
  };
  noboard-tyo = {
    roles = [
      "server"
      "container"
      "dn42"
    ];
    tags = [ "asia" ];
  };
  rabisu-tur = {
    roles = [ "server" ];
    tags = [ "asia" ];
  };
  raksmart-nyc = {
    roles = [ "server" ];
    tags = [
      "us"
      "tunnel"
    ];
  };
  vmiss-lax = {
    roles = [ "server" ];
    tags = [
      "us"
      "web"
      "tunnel"
    ];
  };
  vmrack-lax = {
    roles = [ "server" ];
    tags = [
      "us"
      "tunnel"
    ];
  };
  moecloud-sjc = {
    roles = [ "server" ];
    tags = [
      "us"
      "tunnel"
    ];
  };
  wawo-hkg = {
    roles = [
      "server"
      "dn42"
    ];
    tags = [ "asia" ];
  };
  tencent-pek = {
    roles = [
      "server"
      "container"
    ];
    tags = [ "asia" ];
  };
  vpstown-hkg = {
    roles = [
      "server"
      "container"
    ];
    tags = [
      "asia"
      "web"
    ];
  };
}
