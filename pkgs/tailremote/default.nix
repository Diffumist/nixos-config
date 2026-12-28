{
  cairo,
  cmake,
  coreutils,
  ctestCheckHook,
  curl,
  dbus,
  glib,
  iproute2,
  lib,
  libdrm,
  libei,
  libgbm,
  libnotify,
  libva,
  libxkbcommon,
  linux-pam,
  makeWrapper,
  ninja,
  openssl,
  pango,
  pin,
  pipewire,
  pkg-config,
  python3,
  stdenv,
  systemd,
  wayland,
  wayland-protocols,
  wayland-scanner,
  wl-clipboard,
  x264,
  xdg-utils,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "tailremote";
  inherit (pin) version src;

  postPatch = ''
    substituteInPlace linux/src/main.c \
      --replace-fail '"/usr/share/tailremote/web"' "\"$out/share/tailremote/web\""
    substituteInPlace linux/packaging/tailremote-host.service \
      --replace-fail /usr/bin/tailremote "$out/bin/tailremote"
    substituteInPlace linux/packaging/tailremote.desktop \
      --replace-fail /usr/bin/tailremote tailremote
    patchShebangs linux/packaging/waybar-tailremote.sh
    substituteInPlace linux/src/host/tr_update.c \
      --replace-fail $'    const char *argv[] = {\n        "curl",' $'    const char *argv[] = {\n        "${lib.getExe curl}",'
    # The sandbox has no /usr/bin or /bin/mv, and /tmp lacks root+sticky.
    substituteInPlace linux/tests/test_proc.c \
      --replace-fail ":/usr/bin:/bin" ":${coreutils}/bin"
    substituteInPlace linux/tests/test_wol.c \
      --replace-fail '"/tmp/tr_test_wol_cache_%ld.json"' '"/tmp/tr_test_wol_%ld/cache.json"'
  '';

  nativeBuildInputs = [
    cmake
    makeWrapper
    ninja
    pkg-config
    python3
    wayland-scanner
  ];

  buildInputs = [
    libdrm
    libei
    linux-pam
    openssl
    pipewire
    systemd
    wayland
    wayland-protocols
  ];

  nativeCheckInputs = [
    ctestCheckHook
    curl
    dbus
  ];

  cmakeDir = "../linux";
  cmakeFlags = [
    (lib.cmakeFeature "TAILREMOTE_VERSION" finalAttrs.version)
    # Upstream forces -flto on its static libs; plain ar drops the LTO symbol table.
    (lib.cmakeFeature "CMAKE_AR" "gcc-ar")
    (lib.cmakeFeature "CMAKE_RANLIB" "gcc-ranlib")
  ];

  # Nix store path in test_proc.c overflows snprintf's estimate (already disabled on non-test targets).
  env.NIX_CFLAGS_COMPILE = "-Wno-format-truncation";

  doCheck = true;
  dontUseNinjaCheck = true;
  disabledTests = [
    # Requires UDP multicast and Debian packaging /usr/bin/env stubs unavailable in the sandbox.
    "test_mdns"
    "test_deb_packaging_contract"
  ];
  preCheck = ''
    export HOME="$(mktemp -d)"
    export LD_LIBRARY_PATH="${
      lib.makeLibraryPath [
        curl
        libxkbcommon
        x264
      ]
    }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  '';

  # Upstream CMake has no install rules; mirror linux/packaging/arch/PKGBUILD.
  installPhase = ''
    runHook preInstall

    install -Dm755 tailremote "$out/bin/tailremote"
    install -Dm644 ../linux/packaging/tailremote-host.service -t "$out/lib/systemd/user"
    install -Dm755 ../linux/packaging/waybar-tailremote.sh -t "$out/share/tailremote"
    install -Dm644 ../linux/packaging/tailremote.desktop -t "$out/share/applications"
    cp -r ../web "$out/share/tailremote/web"
    python3 ../scripts/minify-web.py "$out/share/tailremote/web"
    mkdir -p "$out/share/icons/hicolor/scalable/apps" "$out/share/icons/hicolor/180x180/apps"
    ln -s "$out/share/tailremote/web/icon.svg" "$out/share/icons/hicolor/scalable/apps/tailremote.svg"
    ln -s "$out/share/tailremote/web/icon-180.png" "$out/share/icons/hicolor/180x180/apps/tailremote.png"

    runHook postInstall
  '';

  # Add dlopen libs and NVENC driver dir to RPATH after shrink-rpath; leave tailscale/hyprctl on system PATH.
  postFixup = ''
    patchelf --add-rpath "${
      lib.makeLibraryPath [
        cairo
        curl
        glib
        libgbm
        libva
        libxkbcommon
        linux-pam
        pango
        wayland
      ]
    }:/run/opengl-driver/lib" "$out/bin/tailremote"
    wrapProgram "$out/bin/tailremote" --suffix PATH : "${
      lib.makeBinPath [
        curl
        iproute2
        libnotify
        wl-clipboard
        xdg-utils
      ]
    }"
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/tailremote" --version | grep -F "${finalAttrs.version}"
    runHook postInstallCheck
  '';

  meta = {
    description = "Pure-C11 remote desktop host for Hyprland/Omarchy over Tailscale or LAN";
    homepage = "https://tailremote.com";
    changelog = "https://github.com/LewisOrton/tailremote/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.agpl3Only;
    mainProgram = "tailremote";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
