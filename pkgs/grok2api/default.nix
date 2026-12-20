{
  buildGo126Module,
  fetchFromGitHub,
  fetchPnpmDeps,
  lib,
  nodejs_26,
  pnpm_11,
  pnpmConfigHook,
  stdenv,
}:

let
  version = "3.2.0";

  src = fetchFromGitHub {
    owner = "chenyme";
    repo = "grok2api";
    tag = "v${version}";
    hash = "sha256-CY7iRAflytBSZPMiAyKTNKgo5Y+3ggUsaonvRSVU5Ns=";
  };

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
      hash = "sha256-Y0op7RQelWlup5hdaR7BQLiSbnA1tLNUcYDfx0SqdPw=";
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
  vendorHash = "sha256-Q5ajtqSpwA0boYFSuP6k/7grwZOFnXl4yOmIy2nGcjA=";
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
