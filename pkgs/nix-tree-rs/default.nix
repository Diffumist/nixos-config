{
  lib,
  pin,
  pkg-config,
  rustPlatform,
}:

rustPlatform.buildRustPackage {
  pname = "nix-tree-rs";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  nativeBuildInputs = [ pkg-config ];

  # Tests build derivations and query the Nix store, unavailable in the sandbox.
  doCheck = false;

  meta = {
    description = "Interactive Nix dependency tree viewer";
    homepage = "https://github.com/Mic92/nix-tree-rs";
    license = lib.licenses.bsd3;
    mainProgram = "nix-tree";
    platforms = lib.platforms.unix;
  };
}
