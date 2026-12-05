{
  lib,
  bash,
  coreutils,
  curl,
  fetchFromGitHub,
  makeWrapper,
  python3,
  stdenvNoCC,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "acp-ant";
  version = "1.5.9";

  src = fetchFromGitHub {
    owner = "czg86389-hub";
    repo = "ACP-Ant";
    tag = "v${finalAttrs.version}";
    hash = "sha256-GeS0fRU4XvBZ2QD0uaxec6AMJpVRgQJqw8NQat4p2fg=";
  };

  nativeBuildInputs = [ makeWrapper ];

  dontBuild = true;

  # panel.html is looked up next to acp_panel.py. The gateway shells out to
  # bash (proxy.env parsing) and curl (proxy exit-IP test). Upstream's
  # self-update only fires for install.sh installs; the changelog poll is the
  # one part left, and a store path cannot act on it.
  installPhase = ''
    runHook preInstall

    install -Dm644 -t $out/lib/acp-ant acp_ant.py acp_panel.py studio_provider.py panel.html
    makeWrapper ${
      python3.withPackages (ps: [
        ps.fastapi
        ps.httpx
        ps.uvicorn
        ps.websockets
      ])
    }/bin/uvicorn $out/bin/acp-ant \
      --add-flags "acp_ant:app --app-dir $out/lib/acp-ant" \
      --prefix PATH : ${
        lib.makeBinPath [
          bash
          curl
        ]
      } \
      --set-default ACPANT_UPDATE_CHECK_HOURS 0

    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ curl ];
  installCheckPhase = ''
    runHook preInstallCheck

    AGY_ROOT=$TMPDIR AGY_BIN=${coreutils}/bin/true AGY_GATEWAY_KEY=check \
      $out/bin/acp-ant --port 18095 &
    curl -fsS --retry 20 --retry-connrefused --retry-delay 1 http://127.0.0.1:18095/healthz
    kill %1

    runHook postInstallCheck
  '';

  meta = {
    description = "OpenAI/Anthropic-compatible gateway for the official Antigravity CLI over ACP";
    homepage = "https://github.com/czg86389-hub/ACP-Ant";
    license = lib.licenses.mit;
    mainProgram = "acp-ant";
    platforms = lib.platforms.linux;
  };
})
