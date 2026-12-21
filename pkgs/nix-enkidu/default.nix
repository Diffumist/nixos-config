{
  buildGoModule,
  curl,
  git,
  lib,
  makeWrapper,
  ...
}:

buildGoModule {
  pname = "nix-enkidu";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./go.mod
      ./cmd
      ./internal
    ];
  };

  subPackages = [ "cmd/nix-enkidu" ];
  vendorHash = null;

  env.CGO_ENABLED = 0;

  nativeBuildInputs = [ makeWrapper ];

  postInstall = ''
    wrapProgram $out/bin/nix-enkidu \
      --suffix PATH : ${
        lib.makeBinPath [
          curl
          git
        ]
      }
  '';

  meta = {
    description = "Package pin checker and updater for nixos-config";
    license = lib.licenses.mit;
    mainProgram = "nix-enkidu";
    platforms = lib.platforms.linux;
  };
}
