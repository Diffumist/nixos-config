{
  buildGoModule,
  lib,
  pin,
  versionCheckHook,
}:

buildGoModule (finalAttrs: {
  pname = "ssh-mcp";
  inherit (pin) version src;

  vendorHash = pin.hashes.vendorHash;

  # Tag PTY sessions so remote shells skip line editors (flyline auto-pairing mangles typed commands).
  postPatch = ''
    substituteInPlace session.go --replace-fail \
      'if err := session.RequestPty(' \
      '_ = session.Setenv("SSH_MCP", "1"); if err := session.RequestPty('
  '';

  env.CGO_ENABLED = 0;

  ldflags = [
    "-s"
    "-w"
    "-X"
    "main.Version=v${finalAttrs.version}"
  ];

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  meta = {
    description = "MCP server providing persistent, agent-authenticated SSH sessions for AI coding agents";
    homepage = "https://github.com/taigrr/ssh-mcp";
    license = lib.licenses.bsd0;
    mainProgram = "ssh-mcp";
    platforms = lib.platforms.unix;
  };
})
