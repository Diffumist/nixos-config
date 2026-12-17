{
  fetchFromGitHub,
  gettext,
  glib,
  gtk4,
  lib,
  libadwaita,
  pkg-config,
  rustPlatform,
  wrapGAppsHook4,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "cargo-ftp";
  version = "1.3.0";

  src = fetchFromGitHub {
    owner = "hyprlab";
    repo = "cargo";
    tag = "v${finalAttrs.version}";
    hash = "sha256-TsmKLdHxUM67eHn21+9F76/taDkXmyZq20/C+Vp49D0=";
  };

  cargoHash = "sha256-jeuOEq/Yr9A/hXtTLpQmPVOa3mkiKD8n4dKFBsJk9Sg=";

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
