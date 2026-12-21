{ lib }:

let
  packageDirs = lib.filterAttrs (_: ty: ty == "directory") (builtins.readDir ./.);
  packageNames = lib.attrNames packageDirs;
  updateablePackageNames = [
    "alint"
    "apple-emoji-font"
    "cargo-ftp"
    "cloudflare-ip-ranges"
    "concord"
    "grok2api"
    "kikoto"
    "komari-monitor"
    "magpie"
    "mayoi"
    "monbooru"
    "monitor-agent"
    "monitor-hub"
    "monworker"
    "mygo-music"
    "pail"
    "ranet"
    "repicturer"
    "ssh-mcp"
    "sshyard"
    "tailremote"
    "tel42verifier"
    "termgram"
    "wayland-mcp"
    "weavon"
    "winc"
    "xsz"
  ];
in
{
  inherit packageNames updateablePackageNames;
  fromPkgs = pkgs: lib.genAttrs packageNames (name: pkgs.callPackage ./${name} { });
}
