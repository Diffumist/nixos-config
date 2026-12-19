{
  lib,
  pkgsDir ? ./.,
}:

let
  packageDirs = lib.filterAttrs (_: ty: ty == "directory") (builtins.readDir pkgsDir);
  packageNames = lib.attrNames packageDirs;
  updateablePackageNames = [
    "acp-ant"
    "alma"
    "apple-emoji-font"
    "cargo-ftp"
    "cloudflare-ip-ranges"
    "concord"
    "flyline"
    "kikoto"
    "komari-monitor"
    "magpie"
    "mayoi"
    "monbooru"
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
  fromPkgs = pkgs: lib.genAttrs packageNames (name: pkgs.callPackage (pkgsDir + "/${name}") { });
}
