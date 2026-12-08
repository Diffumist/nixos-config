{
  appimageTools,
  fetchurl,
  lib,
}:

let
  pname = "alma";
  version = "0.4.1898";
  src = fetchurl {
    url = "https://github.com/yetone/alma-releases/releases/download/v${version}/alma-${version}-linux-x86_64.AppImage";
    hash = "sha256-obRVBZ9A/ebkke9m0rzAN5sl6spnN92RZ6a/74q0dIg=";
  };
  extracted = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${extracted}/alma.desktop "$out/share/applications/alma.desktop"
    install -Dm644 ${extracted}/alma-256x256.png "$out/share/icons/hicolor/256x256/apps/alma.png"
    install -Dm644 ${extracted}/alma-512x512.png "$out/share/icons/hicolor/512x512/apps/alma.png"
  '';

  meta = {
    description = "Desktop AI agent harness and GUI client for herdr";
    homepage = "https://alma.now";
    changelog = "https://github.com/yetone/alma-releases/releases/tag/v${version}";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "alma";
    platforms = [ "x86_64-linux" ];
  };
}
