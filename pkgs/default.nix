{
  lib,
  pkgsDir ? ./.,
}:

let
  packageDirs = lib.filterAttrs (_: ty: ty == "directory") (builtins.readDir pkgsDir);
  packageNames = lib.attrNames packageDirs;
  updateablePackageNames = [
    "alma"
    "apple-emoji-font"
    "cloudflare-ip-ranges"
    "flyline"
    "kikoto"
    "komari-monitor"
    "magpie"
    "ranet"
    "ssh-mcp"
    "tel42verifier"
    "winc"
    "xsz"
  ];
in
{
  inherit packageNames updateablePackageNames;
  fromPkgs = pkgs: lib.genAttrs packageNames (name: pkgs.callPackage (pkgsDir + "/${name}") { });
}
