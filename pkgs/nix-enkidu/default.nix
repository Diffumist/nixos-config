{
  buildGoModule,
  lib,
  ...
}:

buildGoModule {
  pname = "nix-enkidu";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./go.mod
      ./go.sum
      ./cmd
      ./internal
    ];
  };

  subPackages = [ "cmd/nix-enkidu" ];
  vendorHash = "sha256-pbA/AlBz3cQYRTMnQ/qBPcinYOKokrBLNhkbRTq54gE=";

  env.CGO_ENABLED = 0;

  meta = {
    description = "Package pin checker and updater for nixos-config";
    license = lib.licenses.mit;
    mainProgram = "nix-enkidu";
    platforms = lib.platforms.linux;
  };
}
