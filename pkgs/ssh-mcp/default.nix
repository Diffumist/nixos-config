{
  lib,
  buildGoModule,
  fetchFromGitHub,
  versionCheckHook,
}:

buildGoModule (finalAttrs: {
  pname = "ssh-mcp";
  version = "0.3.3";

  src = fetchFromGitHub {
    owner = "taigrr";
    repo = "ssh-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-MeO2yVGRyJ+IkPa8TTCIH/vp8ro7Ci3szN7Xo2FomKw=";
  };

  vendorHash = "sha256-O/JvL9OxcV5Ve0znHT2lrKM/jsuWvQwi3ylGsW1Ljmc=";

  # Mark sessions so remote shells can skip line editors (flyline's auto-pairing
  # mangles commands typed into the PTY). Ignored by servers without AcceptEnv.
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
