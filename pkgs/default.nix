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
        builtins.intersectAttrs (builtins.functionArgs package) {
          pin = enkidu.mkPin pkgs pinData.${name};
          buildNpmPackage = pkgs.buildNpmPackage.override {
            fetchNpmDeps = pkgs.fetchNpmDeps.override {
              prefetch-npm-deps = pkgs.prefetch-npm-deps.overrideAttrs (old: {
                patches = (old.patches or [ ]) ++ [ ./prefetch-npm-deps.patch ];
              });
            };
          };
        }
      )
    );
}
