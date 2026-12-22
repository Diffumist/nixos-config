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
      ./embed.go
      ./lib.nix
      ./go.mod
      ./go.sum
      ./cmd
      ./internal
    ];
  };

  subPackages = [ "cmd/nix-enkidu" ];
  vendorHash = "sha256-pbA/AlBz3cQYRTMnQ/qBPcinYOKokrBLNhkbRTq54gE=";

  env.CGO_ENABLED = 0;

  postInstall = ''
    install -Dm644 lib.nix "$out/share/nix-enkidu/lib.nix"
  '';

  meta = {
    description = "Declarative package pin checker and updater for Nix repositories";
    license = lib.licenses.mit;
    mainProgram = "nix-enkidu";
    platforms = lib.platforms.linux;
  };
}
