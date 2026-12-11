{
  autoPatchelfHook,
  cairo,
  desktop-file-utils,
  fetchurl,
  fontconfig,
  gdk-pixbuf,
  glib,
  gtk3,
  harfbuzz,
  lib,
  libayatana-appindicator,
  libepoxy,
  libx11,
  makeWrapper,
  pango,
  stdenvNoCC,
  wayland,
  wrapGAppsHook3,
}:

let
  runtimeLibs = [
    cairo
    fontconfig
    gdk-pixbuf
    glib
    gtk3
    harfbuzz
    libayatana-appindicator
    libepoxy
    libx11
    pango
    wayland
  ];
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "mayoi";
  version = "0.23.12";

  src = fetchurl {
    url = "https://github.com/sorrycc/Mayoi/releases/download/v${finalAttrs.version}/mayoi-${finalAttrs.version}-linux-${
      {
        x86_64-linux = "amd64";
        aarch64-linux = "arm64";
      }
      .${stdenvNoCC.hostPlatform.system}
    }.tar.gz";
    hash =
      {
        x86_64-linux = "sha256-I1rsvHFZURFXGF0jcogzq23cJUvTWdM2dltYL1vEjv0=";
        aarch64-linux = "sha256-RdUCg8S582CgbF308V7FnFNhPaoW8w/LBbipKETOxV8=";
      }
      .${stdenvNoCC.hostPlatform.system};
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
    wrapGAppsHook3
  ];

  buildInputs = [ gtk3 ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 mayoi "$out/libexec/mayoi/mayoi"
    install -Dm755 libghostty-vt.so "$out/libexec/mayoi/libghostty-vt.so"
    install -Dm644 icon.png "$out/libexec/mayoi/icon.png"
    install -Dm644 mayoi.desktop "$out/share/applications/mayoi.desktop"
    install -Dm644 mayoi.png "$out/share/pixmaps/mayoi.png"
    substituteInPlace "$out/share/applications/mayoi.desktop" \
      --replace-fail "Exec=mayoi %U" "Exec=$out/bin/mayoi %U"

    runHook postInstall
  '';

  # Adding RPATH with patchelf 0.15.2 corrupts MyGo Go binaries; pass dlopen libs via wrapper.
  postFixup = ''
    makeWrapper "$out/libexec/mayoi/mayoi" "$out/bin/mayoi" \
      "''${gappsWrapperArgs[@]}" \
      --prefix LD_LIBRARY_PATH : "$out/libexec/mayoi:${lib.makeLibraryPath runtimeLibs}"
  '';

  doInstallCheck = stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform;
  nativeInstallCheckInputs = [ desktop-file-utils ];
  installCheckPhase = ''
    runHook preInstallCheck

    HOME="$TMPDIR" "$out/bin/mayoi" --version | grep -Fx "Mayoi ${finalAttrs.version}"
    desktop-file-validate "$out/share/applications/mayoi.desktop"

    runHook postInstallCheck
  '';

  meta = {
    description = "A small, fast code editor written in Go, with a native GPU-drawn UI";
    homepage = "https://usemayoi.com";
    changelog = "https://github.com/sorrycc/Mayoi/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "mayoi";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
