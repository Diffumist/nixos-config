{ lib }:

let
  enkidu = import ./nix-enkidu/lib.nix { inherit lib; };
  packageDirs = lib.filterAttrs (_: ty: ty == "directory") (builtins.readDir ./.);
  packageNames = lib.attrNames packageDirs;
  pinData = enkidu.loadPins ./_src.json;
in
{
  inherit packageNames;
  fromPkgs =
    pkgs:
    lib.genAttrs packageNames (
      name:
      let
        package = import ./${name};
      in
      pkgs.callPackage package (
        lib.optionalAttrs (builtins.functionArgs package ? pin) {
          pin = enkidu.mkPin pkgs pinData.${name};
        }
      )
    );
}
