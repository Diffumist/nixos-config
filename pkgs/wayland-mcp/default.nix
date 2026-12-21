{
  lib,
  libxkbcommon,
  pin,
  pipewire,
  pkg-config,
  rustPlatform,
}:

rustPlatform.buildRustPackage {
  pname = "wayland-mcp";
  inherit (pin) version src;

  cargoHash = pin.hashes.cargoHash;

  nativeBuildInputs = [
    pkg-config
    rustPlatform.bindgenHook
  ];

  buildInputs = [
    libxkbcommon
    pipewire
  ];

  meta = {
    description = "Wayland desktop control and inspection over MCP and the command line";
    homepage = "https://git.418.cat/DiftFork/wayland-mcp";
    license = lib.licenses.mit;
    mainProgram = "wayland-mcp";
    platforms = [ "x86_64-linux" ];
  };
}
