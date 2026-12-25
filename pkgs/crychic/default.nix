{
  alsa-lib,
  appstream,
  buildGoLatestModule,
  cairo,
  desktop-file-utils,
  ffmpeg_9-full,
  fontconfig,
  freetype,
  gdk-pixbuf,
  glib,
  glib-networking,
  glycin-loaders,
  graphene,
  gst_all_1,
  gtk4,
  icu,
  lib,
  libGL,
  libadwaita,
  libepoxy,
  libglycin,
  libnotify,
  libopus,
  libpulseaudio,
  libsoup_3,
  libva,
  libx11,
  libxcursor,
  libxi,
  libxkbcommon,
  libxrandr,
  makeWrapper,
  pango,
  pin,
  pipewire,
  stdenv,
  wayland,
}:

let
  appID = "crychic.moe";
  metainfoID = "moe.crychic.crychic";
  description = "Crychic Matrix client";

  # Loaded with dlopen at runtime because CGO is disabled.
  runtimeLibs = [
    alsa-lib
    cairo
    ffmpeg_9-full
    fontconfig
    freetype
    gdk-pixbuf
    glib
    graphene
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-plugins-base
    gst_all_1.gstreamer
    gtk4
    icu
    libGL
    libadwaita
    libepoxy
    libglycin
    libnotify
    libopus
    libpulseaudio
    libsoup_3
    libva
    libx11
    libxcursor
    libxi
    libxkbcommon
    libxrandr
    pango
    pipewire
    wayland
  ];

  gstPlugins = [
    gst_all_1.gst-libav
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-rs
    gst_all_1.gstreamer
    pipewire
  ];
in
buildGoLatestModule (finalAttrs: {
  pname = "crychic";
  inherit (pin) version src;

  vendorHash = pin.hashes.vendorHash;

  subPackages = [ "cmd/crychic" ];

  doCheck = false;

  tags = [
    "goolm"
    "sqlite_fts5"
  ];

  env.CGO_ENABLED = "0";

  ldflags = [
    "-s"
    "-w"
    "-X github.com/nsgo-dev/nsgo/core.appName=Crychic"
    "-X github.com/nsgo-dev/nsgo/core.appID=${appID}"
    "-X github.com/nsgo-dev/nsgo/core.appVersion=${finalAttrs.version}"
    "-X github.com/nsgo-dev/nsgo/core.appBuild=0"
    "-X github.com/nsgo-dev/nsgo/core.appRelease=1"
    "-X crychic.buildVersion=${finalAttrs.version}"
    "-X crychic.buildCommit=${pin.src.rev}"
    "-X github.com/nsgo-dev/nsgo/internal/backend.singleInstance=strict"
    "-X crychic/internal/applog.glycinVersion=${libglycin.version}"
  ];

  nativeBuildInputs = [ makeWrapper ];

  # Not preBuild, which the go-modules derivation also runs.
  postConfigure = ''
    (
      export HOME="$TMPDIR"
      export GOCACHE="''${GOCACHE:-$TMPDIR/go-cache}"
      GOOS="" GOARCH="" go build -mod=vendor -o "$TMPDIR/nsgo" ./vendor/github.com/nsgo-dev/nsgo/cmd/nsgo

      cd cmd/crychic
      "$TMPDIR/nsgo" i18n

      # Go vendoring omits SQLCipher's license under engine/; append it to notices.
      sqliteNotice=../../vendor/github.com/liustack/sqlite/NOTICE.md
      chmod u+w "$sqliteNotice"
      printf "\nSQLCipher\n\n" >> "$sqliteNotice"
      cat ../../nix/pkgs/crychic/SQLCIPHER-LICENSE >> "$sqliteNotice"

      "$TMPDIR/nsgo" licenses -o "$TMPDIR/THIRD_PARTY_NOTICES.txt" -overlay "$TMPDIR/notices"
    )
    export GOFLAGS="$GOFLAGS -overlay=$TMPDIR/notices/overlay.json"
  '';

  postInstall = ''
    install -Dm644 LICENSE "$out/share/licenses/crychic/LICENSE"
    install -Dm644 "$TMPDIR/THIRD_PARTY_NOTICES.txt" \
      "$out/share/licenses/crychic/THIRD_PARTY_NOTICES.txt"

    install -Dm644 assets/contrib/linux/crychic.moe.desktop.in \
      "$out/share/applications/${appID}.desktop"
    substituteInPlace "$out/share/applications/${appID}.desktop" \
      --replace-fail "@appID@" "${appID}" \
      --replace-fail "@description@" "${description}"

    install -Dm644 assets/contrib/linux/moe.crychic.crychic.metainfo.xml.in \
      "$out/share/metainfo/${metainfoID}.metainfo.xml"
    substituteInPlace "$out/share/metainfo/${metainfoID}.metainfo.xml" \
      --replace-fail "@appID@" "${appID}" \
      --replace-fail "@metainfoID@" "${metainfoID}" \
      --replace-fail "@description@" "${description}"

    install -Dm644 assets/logo/linux/hicolor/scalable/apps/crychic.svg \
      "$out/share/icons/hicolor/scalable/apps/${appID}.svg"
    install -Dm644 assets/logo/linux/hicolor/symbolic/apps/crychic-symbolic.svg \
      "$out/share/icons/hicolor/symbolic/apps/${appID}-symbolic.svg"
  '';

  postFixup = ''
    wrapProgram "$out/bin/crychic" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}" \
      --prefix XDG_DATA_DIRS : "${glib.getSchemaDataDirPath gtk4}:${glycin-loaders}/share" \
      --prefix GIO_EXTRA_MODULES : "${glib-networking}/lib/gio/modules" \
      --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${
        lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0" gstPlugins
      }"
  '';

  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  nativeInstallCheckInputs = [
    appstream
    desktop-file-utils
  ];
  installCheckPhase = ''
    runHook preInstallCheck

    "$out/bin/crychic" --help 2>&1 | grep -F "log-level"
    desktop-file-validate "$out/share/applications/${appID}.desktop"
    appstreamcli validate --no-net --explain "$out/share/metainfo/${metainfoID}.metainfo.xml"

    runHook postInstallCheck
  '';

  meta = {
    inherit description;
    homepage = "https://github.com/crychic-dev/crychic";
    changelog = "https://github.com/crychic-dev/crychic/commits/${pin.src.rev}";
    license = lib.licenses.agpl3Plus;
    mainProgram = "crychic";
    platforms = lib.platforms.linux;
  };
})
