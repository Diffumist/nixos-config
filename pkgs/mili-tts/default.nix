{
  fetchurl,
  lib,
  pin,
  rustPlatform,
  ...
}:

let
  hfRev = "c9bf052c2b6ae813397002a578d862d88e15d766";
  hfBase = "https://huggingface.co/kevinzhow/mili-tts/resolve/${hfRev}";

  trunkModel = fetchurl {
    name = "mili-tts-trunk.gguf";
    url = "${hfBase}/mili-tts-zh-en/mili-tts-zh-en-v0.3.0-trunk-pn1p0-q8_0.gguf";
    sha256 = "7d906c8c849f80d1bec8a5b61e368c3bcbd0ac3d2d1cdcf8dfcf5fe550d3b5a6";
  };

  luchuanAdapter = fetchurl {
    name = "mili-tts-luchuan.film.gguf";
    url = "${hfBase}/mili-tts-zh-en/mili-tts-zh-en-v0.3.0-luchuan-pn1p0-q8_0.film.gguf";
    sha256 = "6e58988e787758a763e47332b47d80ca2c78d8492eabbaed4d6e4835bc118df6";
  };

  yomiModel = fetchurl {
    name = "mili-yomi-zh.gguf";
    url = "${hfBase}/mili-yomi-zh/mili-yomi-zh-q4_1.gguf";
    sha256 = "fe32d8f5f578ffae197ff47a2e3851adc4b15ceafe1a2394245f40fe69d10a7d";
  };
in
rustPlatform.buildRustPackage {
  pname = "mili-tts";
  inherit (pin) version src;

  cargoRoot = "web/wasm";
  buildAndTestSubdir = "web/wasm";
  cargoHash = pin.hashes.cargoHash;

  postPatch = ''
    install -Dm644 ${./cli.rs} web/wasm/src/bin/mili-tts.rs
  '';

  env.MILI_TTS_MODEL_DIR = "${placeholder "out"}/share/mili-tts";

  cargoBuildFlags = [
    "--bin"
    "mili-tts"
  ];

  # Upstream tests require external model paths via env vars; verify the built binary in installCheckPhase instead.
  doCheck = false;

  postInstall = ''
    install -Dm644 ${trunkModel} $out/share/mili-tts/trunk.gguf
    install -Dm644 ${luchuanAdapter} $out/share/mili-tts/luchuan.film.gguf
    install -Dm644 ${yomiModel} $out/share/mili-tts/yomi.gguf
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    out_file="$TMPDIR/smoke.sln24"
    "$out/bin/mili-tts" "北京时间十八点整。" "$out_file"
    test -s "$out_file"
    runHook postInstallCheck
  '';

  meta = {
    description = "Lightweight Mandarin/English neural TTS CLI powered by mili-tts";
    homepage = "https://github.com/kevinzhow/mili-tts";
    license = lib.licenses.asl20;
    mainProgram = "mili-tts";
    platforms = lib.platforms.linux;
  };
}
