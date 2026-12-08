{
  fetchFromGitHub,
  lib,
  rustPlatform,
  ...
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "termgram";
  version = "0.1.52";

  src = fetchFromGitHub {
    owner = "iebb";
    repo = "termgram";
    tag = "v${finalAttrs.version}";
    hash = "sha256-6n+hewUrBf0R0THhUdNr+Qf0yQEpUBeScRvn1dczXIM=";
  };

  cargoHash = "sha256-2Cubzok+BEsd9BIyuS6YWC1KN3cC+Ys49xmb9Jq3Ts4=";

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
