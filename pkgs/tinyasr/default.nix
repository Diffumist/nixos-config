{
  cargo,
  fetchurl,
  gzip,
  lib,
  pin,
  rustc,
  stdenv,
  ...
}:

let
  hfRev = "688bb321efd4609a4ff1378647faba0a6ce4e48e";
  hfBase = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/${hfRev}/models";

  zhModel = fetchurl {
    name = "tinyasr-zh.tzf.gz";
    url = "${hfBase}/zh.tzf.gz";
    sha256 = "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59";
  };

  enModel = fetchurl {
    name = "tinyasr-en-ru-uk.tzf.gz";
    url = "${hfBase}/en-ru-uk.tzf.gz";
    sha256 = "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53";
  };

  lidModel = fetchurl {
    name = "tinyasr-tinylid.bin.gz";
    url = "${hfBase}/tinylid.bin.gz";
    sha256 = "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876";
  };

  vadModel = fetchurl {
    name = "tinyasr-silero_vad.onnx.gz";
    url = "${hfBase}/silero_vad.onnx.gz";
    sha256 = "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13";
  };
in
stdenv.mkDerivation {
  pname = "tinyasr";
  inherit (pin) version src;

  nativeBuildInputs = [
    cargo
    gzip
    rustc
  ];

  postPatch = ''
    install -Dm644 ${./cli.rs} src/bin/tinyasr.rs
  '';

  env.TINYASR_MODEL_DIR = "${placeholder "out"}/share/tinyasr";

  buildPhase = ''
    runHook preBuild
    cargo build --release --offline --bin tinyasr
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 target/release/tinyasr $out/bin/tinyasr
    install -dm755 $out/share/tinyasr
    gzip -dc ${zhModel} > $out/share/tinyasr/zh.tzf
    gzip -dc ${enModel} > $out/share/tinyasr/en-ru-uk.tzf
    gzip -dc ${lidModel} > $out/share/tinyasr/tinylid.bin
    gzip -dc ${vadModel} > $out/share/tinyasr/silero_vad.onnx
    runHook postInstall
  '';

  meta = {
    description = "Lightweight multilingual speech recognition CLI powered by tinyasr";
    homepage = "https://github.com/dkaraush/tinyasr";
    license = lib.licenses.asl20;
    mainProgram = "tinyasr";
    platforms = lib.platforms.linux;
  };
}
