{
  cairo,
  cmake,
  coreutils,
  curl,
  fetchFromGitHub,
  glib,
  iproute2,
  lib,
  libgbm,
  libnotify,
  libva,
  libxkbcommon,
  makeWrapper,
  ninja,
  openssl,
  pango,
  pipewire,
  pkg-config,
  python3,
  stdenv,
  wayland,
  wayland-protocols,
  wayland-scanner,
  wl-clipboard,
  xdg-utils,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "tailremote";
  version = "2.2.0";

  src = fetchFromGitHub {
    owner = "LewisOrton";
    repo = "tailremote";
    tag = "v${finalAttrs.version}";
    hash = "sha256-mvMslrXWk2i3kBfrKVyVNoIr88cmDOXGZaYnZgU+reE=";
  };

  postPatch = ''
    substituteInPlace linux/src/main.c \
      --replace-fail '"/usr/share/tailremote/web"' "\"$out/share/tailremote/web\""
    substituteInPlace linux/packaging/tailremote-host.service \
      --replace-fail /usr/bin/tailremote "$out/bin/tailremote"
    substituteInPlace linux/packaging/tailremote.desktop \
      --replace-fail /usr/bin/tailremote tailremote
    patchShebangs linux/packaging/waybar-tailremote.sh
    # The sandbox has no /usr/bin or /bin/mv.
    substituteInPlace linux/tests/test_proc.c \
      --replace-fail ":/usr/bin:/bin" ":${coreutils}/bin"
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
    openssl
    pipewire
    wayland
    wayland-protocols
  ];

  cmakeDir = "../linux";
  cmakeFlags = [
    (lib.cmakeFeature "TAILREMOTE_VERSION" finalAttrs.version)
    # Upstream forces -flto on its static libs; plain ar drops the LTO symbol table.
    (lib.cmakeFeature "CMAKE_AR" "gcc-ar")
    (lib.cmakeFeature "CMAKE_RANLIB" "gcc-ranlib")
  ];

  # The store path substituted into test_proc.c overflows its snprintf estimate;
  # upstream already disables this warning for every non-test target.
  env.NIX_CFLAGS_COMPILE = "-Wno-format-truncation";

  doCheck = true;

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

  # Everything beyond wayland/pipewire/openssl is dlopen()ed, so it must go in
  # RPATH after the fixup phase's shrink-rpath. NVENC comes from the driver dir.
  # tailscale and hyprctl are left to the system PATH on purpose.
  postFixup = ''
    patchelf --add-rpath "${
      lib.makeLibraryPath [
        cairo
        curl
        glib
        libgbm
        libva
        libxkbcommon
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
