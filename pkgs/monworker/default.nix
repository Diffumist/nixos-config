{
  autoPatchelfHook,
  fetchurl,
  lib,
  stdenv,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "monworker";
  version = "1.1.0";

  src = fetchurl {
    url = "https://github.com/monbooru/monworker/releases/download/v${finalAttrs.version}/monworker_${finalAttrs.version}_linux_amd64.tar.gz";
    hash = "sha256-nAZ/jHDaeu+RLBWzYaBoyHDw2RYS+cXi7fYqjFqRsik=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];
  installPhase = ''
    runHook preInstall
    install -Dm755 monworker -t "$out/bin"
    install -Dm644 libonnxruntime.so -t "$out/bin"
    install -Dm644 LICENSE -t "$out/share/licenses/monworker"
    install -Dm644 licenses/onnxruntime/* -t "$out/share/licenses/onnxruntime"
    runHook postInstall
  '';

  meta = {
    description = "CPU inference worker for Monbooru with ONNX Runtime";
    homepage = "https://github.com/monbooru/monworker";
    license = lib.licenses.agpl3Only;
    mainProgram = "monworker";
    platforms = [ "x86_64-linux" ];
  };
})
