{
  buildGoModule,
  curl,
  lib,
  makeBinaryWrapper,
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
  nativeBuildInputs = [ makeBinaryWrapper ];

  postInstall = ''
    install -Dm644 lib.nix "$out/share/nix-enkidu/lib.nix"
  '';

  postFixup = ''
    wrapProgram "$out/bin/nix-enkidu" --prefix PATH : ${lib.makeBinPath [ curl ]}
  '';

  meta = {
    description = "Declarative package pin checker and updater for Nix repositories";
    license = lib.licenses.mit;
    mainProgram = "nix-enkidu";
    platforms = lib.platforms.linux;
  };
}
