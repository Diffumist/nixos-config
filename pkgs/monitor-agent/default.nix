{
  fetchFromGitHub,
  lib,
  rustPlatform,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "monitor-agent";
  version = "1.3.1";

  src = fetchFromGitHub {
    owner = "monitor-probe";
    repo = "agent";
    tag = "v${finalAttrs.version}";
    hash = "sha256-e26383aTu9eFn3R9YV9iFkjMsevL59h+sX+e9qNKBCA=";
  };

  cargoHash = "sha256-EuB1wX/rplTN3GOqOg8LCPtnSLjKRF4Cti+q4fochwA=";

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
