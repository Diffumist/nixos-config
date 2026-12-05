{
  fetchFromGitHub,
  lib,
  lld,
  rustPlatform,
  stdenv,
  ...
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "weavon";
  version = "0.2.0";

  src = fetchFromGitHub {
    owner = "weavon";
    repo = "weavon";
    tag = "v${finalAttrs.version}";
    hash = "sha256-jTxaqgPyaiYkakSb1GhGvc6udOFX1/eWVace8c5G2us=";
  };

  cargoHash = "sha256-lvONh55pTw+OzQfVe085GqAz0eTr84T2sgBuTWyNKMY=";

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ lld ];

  # weavon-lua bundles Lua 5.4.8 statically, which mlua references later on the
  # link line; lld resolves static archives regardless of order (matching
  # upstream Rust 1.99's default rust-lld on Linux).
  env.RUSTFLAGS = lib.optionalString stdenv.hostPlatform.isLinux "-C link-arg=-fuse-ld=lld";

  cargoBuildFlags = [
    "-p"
    "weavon-cli"
  ];

  # Integration tests include a 66k-unit Pandoc conformance suite and FHS
  # helpers (/bin/cat, interactive bash completion) unsuitable for Nix sandboxes.
  cargoTestFlags = [
    "-p"
    "weavon-cli"
    "--lib"
    "--bins"
  ];

  meta = {
    description = "Drop-in Pandoc 3.13 replacement in safe Rust";
    homepage = "https://weavon.org";
    license = with lib.licenses; [
      mit
      asl20
    ];
    mainProgram = "weavon";
    platforms = lib.platforms.unix;
  };
})
