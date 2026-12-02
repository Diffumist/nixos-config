{
  buildGo126Module,
  buildNpmPackage,
  fetchFromGitHub,
  ffmpeg,
  lib,
  makeWrapper,
  nodejs_24,
}:

let
  version = "0.11.1";
  src = fetchFromGitHub {
    owner = "yexca";
    repo = "kikoto";
    tag = "v${version}";
    hash = "sha256-WujW35BNF7EqIgpDzMuuljtOaAldjnPGzoQ0ZZC0mas=";
  };

  frontend = buildNpmPackage {
    pname = "kikoto-frontend";
    inherit version src;
    sourceRoot = "${src.name}/frontend";
    nodejs = nodejs_24;
    npmDepsFetcherVersion = 2;
    npmDepsHash = "sha256-ApE1MZSwsLEA2XBwRduXHPQpFlMGew/SXCP5KtTK3Dk=";
    env.npm_config_engine_strict = "false";

    installPhase = ''
      runHook preInstall
      cp -r dist "$out"
      runHook postInstall
    '';
  };
in
buildGo126Module {
  pname = "kikoto";
  inherit version src;
  modRoot = "backend";
  subPackages = [ "cmd/kikoto" ];
  vendorHash = "sha256-XiLPMevOu8AMPENKvjvpha/tXcdV7jhl9lOb1ulOhwo=";
  env.CGO_ENABLED = 0;
  ldflags = [
    "-s"
    "-w"
    "-X github.com/yexca/kikoto/backend/internal/buildinfo.Version=v${version}"
  ];

  nativeBuildInputs = [ makeWrapper ];
  postInstall = ''
    wrapProgram "$out/bin/kikoto" \
      --set-default KIKOTO_STATIC_DIR "${frontend}" \
      --prefix PATH : "${lib.makeBinPath [ ffmpeg ]}"
  '';

  passthru.npmDeps = frontend.npmDeps;
  meta = {
    description = "Self-hosted audio library and web player for DLsite works";
    homepage = "https://github.com/yexca/kikoto";
    license = lib.licenses.agpl3Only;
    mainProgram = "kikoto";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
