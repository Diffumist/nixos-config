{
  gettext,
  glib,
  gtk4,
  lib,
  libadwaita,
  pin,
  pkg-config,
  rustPlatform,
  wrapGAppsHook4,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "cargo-ftp";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  nativeBuildInputs = [
    gettext
    glib
    pkg-config
    wrapGAppsHook4
  ];

  buildInputs = [
    gtk4
    libadwaita
  ];

  # Launcher, metainfo, icons and message catalogues; the same script every upstream package runs.
  postInstall = ''
    sh tools/install-data.sh "$out"
  '';

  meta = {
    description = "GNOME file transfer client for FTP, FTPS, SFTP, WebDAV and S3";
    homepage = "https://cargo.hyprlab.co";
    changelog = "https://github.com/hyprlab/cargo/blob/v${finalAttrs.version}/CHANGELOG.md";
    license = lib.licenses.agpl3Plus;
    mainProgram = "cargo-ftp";
    platforms = lib.platforms.linux;
  };
})
