{
  buildGo126Module,
  fetchPnpmDeps,
  lib,
  nodejs_26,
  pin,
  pnpm_11,
  pnpmConfigHook,
  stdenv,
}:

let
  inherit (pin) version src;

  frontend = stdenv.mkDerivation (finalAttrs: {
    pname = "grok2api-frontend";
    inherit version src;

    sourceRoot = "${finalAttrs.src.name}/frontend";

    pnpmDeps = fetchPnpmDeps {
      inherit (finalAttrs)
        pname
        version
        src
        sourceRoot
        ;
      pnpm = pnpm_11;
      fetcherVersion = 4;
      hash = pin.hashes.pnpmDeps;
    };

    nativeBuildInputs = [
      nodejs_26
      pnpm_11
      pnpmConfigHook
    ];

    buildPhase = ''
      runHook preBuild
      pnpm build
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      cp -r dist "$out"
      runHook postInstall
    '';
  });
in
buildGo126Module {
  pname = "grok2api";
  inherit version src;

  modRoot = "backend";
  subPackages = [ "cmd/grok2api" ];
  vendorHash = pin.hashes.vendorHash;
  env.CGO_ENABLED = 0;

  ldflags = [
    "-s"
    "-w"
    "-X github.com/chenyme/grok2api/backend/internal/buildinfo.Version=v${version}"
  ];

  postInstall = ''
    mkdir -p "$out/share/grok2api/frontend"
    cp -r "${frontend}" "$out/share/grok2api/frontend/dist"
  '';

  passthru = {
    inherit frontend;
    pnpmDeps = frontend.pnpmDeps;
  };

  meta = {
    description = "Multi-account API gateway for Grok Build, Grok Web, and Grok Console";
    homepage = "https://github.com/chenyme/grok2api";
    changelog = "https://github.com/chenyme/grok2api/releases/tag/v${version}";
    license = lib.licenses.mit;
    mainProgram = "grok2api";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
