{
  fetchurl,
  lib,
  stdenv,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "concord";
  version = "0.1.1+3";

  src = fetchurl {
    url = "https://github.com/concord-net/concord/releases/download/v${finalAttrs.version}/concord-v${
      lib.replaceStrings [ "+" ] [ "." ] finalAttrs.version
    }-${stdenv.hostPlatform.parsed.cpu.name}-unknown-linux-gnu.tar.gz";
    hash =
      {
        x86_64-linux = "sha256-JxW8aGUaxUSwL12MEMn8SurCLNGgJKA2fib45INhSBE=";
        aarch64-linux = "sha256-1aq46IW9+flcTgyuwSpfepGIIhy87+G8tAGKN8KnJRw=";
      }
      .${stdenv.hostPlatform.system};
  };

  sourceRoot = ".";

  dontConfigure = true;
  dontBuild = true;
  # The core verifies libconcord_tsnet.so against a sha256 pinned at build time,
  # so nothing in fixup may rewrite it; only the core itself is patched below.
  dontPatchELF = true;
  dontStrip = true;

  # The core looks for the library next to its resolved executable path.
  installPhase = ''
    runHook preInstall

    install -Dm755 concord libconcord_tsnet.so -t "$out/libexec/concord"
    patchelf \
      --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
      --set-rpath "${lib.makeLibraryPath [ stdenv.cc.cc.lib ]}" \
      "$out/libexec/concord/concord"
    mkdir -p "$out/bin"
    ln -s "$out/libexec/concord/concord" "$out/bin/concord"
    install -Dm644 THIRD_PARTY_NOTICES.md -t "$out/share/licenses/concord"

    runHook postInstall
  '';

  doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/concord" run --help | grep -F "Usage: concord run"
    # dist.json records the sha256 the core pins for the library.
    grep -F "$(sha256sum < "$out/libexec/concord/libconcord_tsnet.so" | cut -d' ' -f1)" dist.json
    runHook postInstallCheck
  '';

  meta = {
    description = "Proxy core written in Rust that reads Clash profiles";
    homepage = "https://github.com/concord-net/concord";
    changelog = "https://github.com/concord-net/concord/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.gpl3Plus;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "concord";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
