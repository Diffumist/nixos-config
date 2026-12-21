{
  atk,
  cairo,
  fetchurl,
  fontconfig,
  gdk-pixbuf,
  glib,
  glib-networking,
  gtk-layer-shell,
  gtk3,
  harfbuzz,
  lib,
  libayatana-appindicator,
  libdbusmenu-gtk3,
  libepoxy,
  libsecret,
  libsoup_3,
  libx11,
  makeWrapper,
  nix-update-script,
  pango,
  stdenv,
  wayland,
  webkitgtk_4_1,
  wrapGAppsHook3,
}:

let
  version = "1.14.0";

  runtimeLibs = [
    atk
    cairo
    fontconfig
    gdk-pixbuf
    glib
    gtk-layer-shell
    gtk3
    harfbuzz
    libayatana-appindicator
    libdbusmenu-gtk3
    libepoxy
    libsecret
    libsoup_3
    libx11
    pango
    wayland
    webkitgtk_4_1
  ];
in
stdenv.mkDerivation {
  pname = "sshyard";
  inherit version;

  src = fetchurl {
    url = "https://github.com/Licoy/sshyard/releases/download/v${version}/sshyard-${version}-linux-amd64.tar.gz";
    hash = "sha256-JGsFUO4z74owjnY/fTzVuwKuMRzdu1mN0L9FUcw9gFw=";
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    makeWrapper
    wrapGAppsHook3
  ];

  buildInputs = [
    glib-networking
    gtk3
    webkitgtk_4_1
  ];

  dontConfigure = true;
  dontBuild = true;
  dontPatchELF = true;
  dontStrip = true;
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/libexec/sshyard" "$out/bin" "$out/share/licenses/sshyard"
    install -Dm755 sshyard "$out/libexec/sshyard/sshyard"
    install -Dm644 icon.png "$out/libexec/sshyard/icon.png"
    install -Dm644 sshyard.desktop "$out/share/applications/sshyard.desktop"
    install -Dm644 sshyard.png "$out/share/pixmaps/sshyard.png"
    cp -r licenses/. "$out/share/licenses/sshyard/"

    runHook postInstall
  '';

  postFixup = ''
    patchelf --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
      "$out/libexec/sshyard/sshyard"
    makeWrapper "$out/libexec/sshyard/sshyard" "$out/bin/sshyard" \
      "''${gappsWrapperArgs[@]}" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}"
  '';

  passthru.nixUpdateUseUpdateScript = true;
  passthru.updateScript = nix-update-script {
    extraArgs = [ "--use-github-releases" ];
  };

  meta = {
    description = "Native desktop SSH and SFTP client with terminal, file management, and AI assistance";
    homepage = "https://sshyard.com";
    changelog = "https://github.com/Licoy/sshyard/releases/tag/v${version}";
    license = lib.licenses.agpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "sshyard";
    platforms = [ "x86_64-linux" ];
  };
}
