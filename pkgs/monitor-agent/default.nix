{
  lib,
  pin,
  rustPlatform,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "monitor-agent";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  doCheck = false;

  meta = {
    description = "Linux monitoring agent for the monitor hub";
    homepage = "https://github.com/monitor-probe/agent";
    changelog = "https://github.com/monitor-probe/agent/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "monitor-agent";
    platforms = lib.platforms.linux;
  };
})
