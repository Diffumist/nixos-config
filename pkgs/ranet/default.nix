{
  lib,
  pin,
  rustPlatform,
  ...
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "ranet";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  # Upstream skips this DNS-dependent snapshot in Nix builds.
  checkFlags = [ "--skip=address::test::remote" ];

  meta = {
    description = "Configure a full mesh of IPsec tunnels with strongSwan";
    homepage = "https://github.com/NickCao/ranet";
    license = lib.licenses.mit;
    mainProgram = "ranet";
    platforms = lib.platforms.linux;
  };
})
