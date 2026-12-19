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
  version = "0.3.1";

  src = fetchFromGitHub {
    owner = "weavon";
    repo = "weavon";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ewP8bJMkeHtR9SvGiU9QKZhrlG3qXNgPLr67Bbrclbg=";
  };

  cargoHash = "sha256-bN9hqzqZ2B6GrTUAe1hleY52cZIOqv6JtAU8wveXlNE=";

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

  # These tests check every ancestor of a temporary program, including /
  # which can appear owned by nobody in the Linux Nix sandbox.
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
