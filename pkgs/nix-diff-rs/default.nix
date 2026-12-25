{
  lib,
  pin,
  rustPlatform,
}:

rustPlatform.buildRustPackage {
  pname = "nix-diff-rs";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  env.NIX_CFLAGS_COMPILE = "-Wno-error";

  # Integration tests require a live Nix store.
  doCheck = false;

  meta = {
    description = "Explain why two Nix derivations differ";
    homepage = "https://github.com/Mic92/nix-diff-rs";
    license = lib.licenses.bsd3;
    mainProgram = "nix-diff";
    platforms = lib.platforms.unix;
  };
}
