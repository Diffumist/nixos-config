{
  lib,
  pin,
  rustPlatform,
  ...
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "termgram";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  # fetchCargoVendor unpacks git workspace members as <name>-<version>, while
  # yazi-macro::config_preset! resolves ../yazi-config/preset/*.toml.
  postPatch = ''
    for dir in "$cargoDepsCopy"/source-git-*/yazi-config-*; do
      test -d "$dir"
      ln -s "$(basename "$dir")" "$(dirname "$dir")/yazi-config"
    done
  '';

  env.TERMGRAM_BUILD_VERSION = finalAttrs.version;

  meta = {
    description = "A lightweight, keyboard-first Telegram client for the terminal";
    homepage = "https://github.com/iebb/termgram";
    license = lib.licenses.mit;
    mainProgram = "tg";
    platforms = lib.platforms.unix;
  };
})
