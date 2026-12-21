{
  autoPatchelfHook,
  cairo,
  desktop-file-utils,
  fontconfig,
  gdk-pixbuf,
  glib,
  gtk4,
  gtk4-layer-shell,
  harfbuzz,
  lib,
  libsecret,
  libx11,
  pango,
  pin,
  stdenvNoCC,
  vulkan-loader,
  wrapGAppsHook4,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "pail";
  inherit (pin) version;

  src = pin.sources.${stdenvNoCC.hostPlatform.system};

  nativeBuildInputs = [
    autoPatchelfHook
    wrapGAppsHook4
  ];
  buildInputs = [ gtk4 ];

  dontBuild = true;
  dontStrip = true;
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 pail-desktop $out/bin/pail-desktop
    install -Dm644 pail.desktop $out/share/applications/pail.desktop
    install -Dm644 pail.png $out/share/icons/hicolor/256x256/apps/pail.png
    install -Dm644 LICENSE $out/share/licenses/pail/LICENSE
    substituteInPlace $out/share/applications/pail.desktop \
      --replace-fail "Exec=pail-desktop" "Exec=$out/bin/pail-desktop"

    runHook postInstall
  '';

  # Adding RPATH with patchelf 0.15.2 corrupts this Go binary; MyGo uses dlopen.
  preFixup = ''
    gappsWrapperArgs+=(--prefix LD_LIBRARY_PATH : ${
      lib.makeLibraryPath [
        cairo
        fontconfig
        gdk-pixbuf
        glib
        gtk4
        gtk4-layer-shell
        harfbuzz
        libsecret
        libx11
        pango
        vulkan-loader
      ]
    })
  '';

  postFixup = ''
    wrapGApp $out/bin/pail-desktop
    makeWrapper $out/bin/pail-desktop $out/bin/pail --set PAIL_CLI 1
  '';

  doInstallCheck = stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform;
  nativeInstallCheckInputs = [ desktop-file-utils ];
  installCheckPhase = ''
    runHook preInstallCheck

    $out/bin/pail version | grep -Fx "pail ${finalAttrs.version}"
    $out/bin/pail-desktop --version | grep -Fx "Pail ${finalAttrs.version}"
    desktop-file-validate $out/share/applications/pail.desktop

    runHook postInstallCheck
  '';

  meta = {
    description = "Desktop manager and command-line client for S3-compatible object storage";
    homepage = "https://github.com/DejavuMoe/Pail";
    changelog = "https://github.com/DejavuMoe/Pail/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "pail-desktop";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
