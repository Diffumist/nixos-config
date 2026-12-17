{
  alsa-lib,
  cairo,
  fetchurl,
  ffmpeg,
  fontconfig,
  gdk-pixbuf,
  glib,
  glib-networking,
  gst_all_1,
  gtk4,
  gtk4-layer-shell,
  harfbuzz,
  lib,
  libpulseaudio,
  libsecret,
  libsoup_3,
  libx11,
  makeWrapper,
  pango,
  stdenv,
  vulkan-loader,
  webkitgtk_6_0,
  wrapGAppsHook4,
  yt-dlp,
}:

let
  version = "0.1.27";

  runtimeLibs = [
    alsa-lib
    cairo
    fontconfig
    gdk-pixbuf
    glib
    gst_all_1.gst-plugins-base
    gst_all_1.gstreamer
    gtk4
    gtk4-layer-shell
    harfbuzz
    libpulseaudio
    libsecret
    libsoup_3
    libx11
    pango
    vulkan-loader
    webkitgtk_6_0
  ];
in
stdenv.mkDerivation {
  pname = "mygo-music";
  inherit version;

  src = fetchurl {
    url = "https://github.com/egoist/mygo-music/releases/download/v${version}/mygo-music-${version}-linux-amd64.tar.gz";
    hash = "sha256-QIt7jaCBLZ3rFHHhbFapbGjytKaGgVCJF50ICjA5LI0=";
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    makeWrapper
    wrapGAppsHook4
  ];

  # The GStreamer plugins are here for the wrapper's GST_PLUGIN_SYSTEM_PATH_1_0.
  buildInputs = [
    glib-networking
    gst_all_1.gst-libav
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gtk4
    webkitgtk_6_0
  ];

  dontConfigure = true;
  dontBuild = true;
  dontPatchELF = true;
  dontStrip = true;
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/libexec/mygo-music" "$out/bin"
    install -Dm755 mygo-music "$out/libexec/mygo-music/mygo-music"
    install -Dm644 icon.png "$out/libexec/mygo-music/icon.png"
    install -Dm644 mygo-music.desktop "$out/share/applications/mygo-music.desktop"
    install -Dm644 mygo-music.png "$out/share/pixmaps/mygo-music.png"

    runHook postInstall
  '';

  postFixup = ''
    patchelf --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
      "$out/libexec/mygo-music/mygo-music"
    makeWrapper "$out/libexec/mygo-music/mygo-music" "$out/bin/mygo-music" \
      "''${gappsWrapperArgs[@]}" \
      --prefix PATH : "${
        lib.makeBinPath [
          ffmpeg
          yt-dlp
        ]
      }" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}"
  '';

  meta = {
    description = "A native music player you extend with plugins";
    homepage = "https://music.egoist.dev";
    changelog = "https://github.com/egoist/mygo-music/releases/tag/v${version}";
    license = lib.licenses.agpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "mygo-music";
    platforms = [ "x86_64-linux" ];
  };
}
