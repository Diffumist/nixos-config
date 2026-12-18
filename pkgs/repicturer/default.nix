{
  cmake,
  copyDesktopItems,
  fetchFromGitHub,
  fetchurl,
  lib,
  libGL,
  libx11,
  libxcursor,
  libxext,
  libxi,
  libxinerama,
  libxrandr,
  libxrender,
  makeDesktopItem,
  ninja,
  stdenv,
  unzip,
  vulkan-loader,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "repicturer";
  version = "3.1";

  src = fetchFromGitHub {
    owner = "Valdraath";
    repo = "repicturer";
    tag = "v${finalAttrs.version}";
    hash = "sha256-w8NIosL91FNY77A+Lc+gEkyr+0oA4dX+eGtJrC9+LHg=";
  };

  # Upstream ships the model weights only in release bundles.
  models = fetchurl {
    url = "https://github.com/Valdraath/repicturer/releases/download/v${finalAttrs.version}/RePicturer-linux.zip";
    hash = "sha256-CL7J+7BuqJZNULNOIixSAwJ/tr6SQiNUCK1FgVnw9v0=";
  };

  nativeBuildInputs = [
    cmake
    copyDesktopItems
    ninja
    unzip
  ];

  postPatch = ''
    substituteInPlace gui/MainDialog.cpp --replace-fail 'return JoinPath(exeDir, SettingFileName);' '
        const char* xdg = getenv("XDG_CONFIG_HOME");
        const auto dir = JoinPath(xdg && *xdg ? xdg : JoinPath(HomeFolder(), ".config"), "repicturer");
        CreateDirs(dir);
        return JoinPath(dir, SettingFileName);'
  '';

  cmakeFlags = [ "-DW2X_VERSION=${finalAttrs.version}" ];

  desktopItems = [
    (makeDesktopItem {
      name = "repicturer";
      desktopName = "RePicturer";
      comment = "Upscale and denoise images with Vulkan";
      exec = "repicturer %F";
      icon = "repicturer";
      categories = [
        "Graphics"
        "RasterGraphics"
      ];
      mimeTypes = [
        "image/png"
        "image/jpeg"
        "image/webp"
        "image/bmp"
        "image/tiff"
        "image/x-tga"
      ];
      startupWMClass = "RePicturer";
    })
  ];

  installPhase = ''
    runHook preInstall

    dir=$out/libexec/repicturer
    mkdir -p "$dir" "$out/bin"
    install -m755 bin/{RePicturer,repicturer-cli} "$dir"
    cp -r ../resources/{fonts,lang,crop_size_list.txt} "$dir"
    unzip -q "$models" 'RePicturer-linux/models-*'
    mv RePicturer-linux/models-* "$dir/"
    ln -s "$dir/RePicturer" "$out/bin/repicturer"
    ln -s "$dir/repicturer-cli" "$out/bin/repicturer-cli"
    install -Dm644 ../resources/icon_512.png "$out/share/icons/hicolor/512x512/apps/repicturer.png"
    mkdir -p "$out/share/doc/repicturer"
    cp -r ../{LICENSE,THIRD_PARTY_LICENSES.md,licenses,docs/"CLI Guide"} "$out/share/doc/repicturer/"

    runHook postInstall
  '';

  # The bundled GLFW and ncnn load these libraries at runtime.
  postFixup = ''
    patchelf --add-rpath ${
      lib.makeLibraryPath [
        libGL
        libx11
        libxcursor
        libxext
        libxi
        libxinerama
        libxrandr
        libxrender
      ]
    } "$out/libexec/repicturer/RePicturer"
    patchelf --add-rpath ${
      lib.makeLibraryPath [ vulkan-loader ]
    } "$out/libexec/repicturer/repicturer-cli"
  '';

  meta = {
    description = "Desktop image upscaler and denoiser with waifu2x, Real-CUGAN and Real-ESRGAN";
    homepage = "https://github.com/Valdraath/repicturer";
    changelog = "https://github.com/Valdraath/repicturer/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "repicturer";
    platforms = [ "x86_64-linux" ];
  };
})
