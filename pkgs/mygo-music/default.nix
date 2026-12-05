{
  alsa-lib,
  atk,
  cairo,
  fetchurl,
  ffmpeg,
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
  libpulseaudio,
  libsecret,
  libsoup_3,
  libx11,
  makeWrapper,
  pango,
  stdenv,
  wayland,
  webkitgtk_4_1,
  wrapGAppsHook3,
  yt-dlp,
}:

let
  version = "0.1.26";

  runtimeLibs = [
    alsa-lib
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
    libpulseaudio
    libsecret
    libsoup_3
    libx11
    pango
    wayland
    webkitgtk_4_1
  ];
in
stdenv.mkDerivation {
  pname = "mygo-music";
  inherit version;

  src = fetchurl {
    url = "https://github.com/egoist/mygo-music/releases/download/v${version}/mygo-music-${version}-linux-amd64.tar.gz";
    hash = "sha256-iy7D/U7xhP9vt/RhTdSPGQcap7j3U5LKiD87QpKl2kA=";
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
