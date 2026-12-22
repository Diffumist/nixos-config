{
  lib,
  lld,
  pin,
  rustPlatform,
  stdenv,
  ...
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "weavon";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ lld ];

  # lld resolves mlua's reference to weavon-lua's static Lua archive regardless of link order.
  env.RUSTFLAGS = lib.optionalString stdenv.hostPlatform.isLinux "-C link-arg=-fuse-ld=lld";

  cargoBuildFlags = [
    "-p"
    "weavon-cli"
  ];

  # Skip integration tests: 66k-unit Pandoc suite and FHS helpers unsuitable for the Nix sandbox.
  cargoTestFlags = [
    "-p"
    "weavon-cli"
    "--lib"
    "--bins"
  ];

  # These tests check every ancestor including /, which appears owned by nobody in the Linux sandbox.
  checkFlags = lib.optionals stdenv.hostPlatform.isLinux [
    "--skip=native::trust::tests::the_guard_checks_the_bytes_that_the_caller_runs_and_not_the_file"
    "--skip=native::trust::tests::the_rule_check_of_a_program_comes_before_its_hash"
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
