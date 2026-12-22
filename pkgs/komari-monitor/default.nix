{
  lib,
  pin,
  stdenvNoCC,
  ...
}:

stdenvNoCC.mkDerivation {
  pname = "komari-monitor";
  inherit (pin) version;
  src = pin.sources.${stdenvNoCC.hostPlatform.system};

  dontUnpack = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 "$src" "$out/bin/komari"

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    "$out/bin/komari" --help >/dev/null

    runHook postInstallCheck
  '';

  meta = {
    description = "Lightweight self-hosted server monitoring solution";
    homepage = "https://github.com/komari-monitor/komari";
    license = lib.licenses.mit;
    mainProgram = "komari";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
