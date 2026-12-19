{
  fetchFromGitea,
  lib,
  libxkbcommon,
  nix-update-script,
  pipewire,
  pkg-config,
  rustPlatform,
}:

rustPlatform.buildRustPackage {
  pname = "wayland-mcp";
  version = "0.6.0-unstable-2026-12-19";

  src = fetchFromGitea {
    domain = "git.418.cat";
    owner = "DiftFork";
    repo = "wayland-mcp";
    rev = "ba153204992f452e6114a264ef29f5602b05c0eb";
    hash = "sha256-aJa9gJNwyTMn4oM+J74djlBFF64yKRrxeaamqwEX00s=";
  };

  cargoHash = "sha256-d2G5eK35olJHB22Yx3tim3246XH/BhZmtBh8bm8ec/g=";

  nativeBuildInputs = [
    pkg-config
    rustPlatform.bindgenHook
  ];

  buildInputs = [
    libxkbcommon
    pipewire
  ];

  passthru.nixUpdateUseUpdateScript = true;
  passthru.updateScript = nix-update-script {
    extraArgs = [ "--version=branch=fix/niri-virtual-keyboard-modifiers" ];
  };

  meta = {
    description = "Wayland desktop control and inspection over MCP and the command line";
    homepage = "https://git.418.cat/DiftFork/wayland-mcp";
    license = lib.licenses.mit;
    mainProgram = "wayland-mcp";
    platforms = [ "x86_64-linux" ];
  };
}
