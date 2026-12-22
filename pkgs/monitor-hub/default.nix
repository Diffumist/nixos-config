{
  buildNpmPackage,
  cacert,
  curl,
  lib,
  makeWrapper,
  nodejs_24,
  pin,
  pkg-config,
  runCommand,
  rustPlatform,
  sqlite,
  tzdata,
}:

let
  inherit (pin) version src;

  theme =
    runCommand "monitor-theme-default"
      {
        nativeBuildInputs = [
          cacert
          curl
        ];
        impureEnvVars = lib.fetchers.proxyImpureEnvVars;
        outputHash = pin.hashes.theme;
        outputHashAlgo = "sha256";
        outputHashMode = "recursive";
        meta = {
          description = "Default web theme pinned by monitor-hub";
          homepage = "https://github.com/monitor-probe/monitor-theme-default";
          license = lib.licenses.mit;
          platforms = lib.platforms.all;
        };
      }
      ''
        mkdir scripts
        cp ${src}/scripts/theme.sh scripts/
        cp ${src}/web-theme.pin .
        sh scripts/theme.sh
        mv target/theme "$out"
      '';

  webAdmin = buildNpmPackage {
    pname = "monitor-hub-web-admin";
    inherit version src;
    sourceRoot = "${src.name}/web-admin";
    nodejs = nodejs_24;
    npmDepsFetcherVersion = 2;
    npmDepsHash = pin.hashes.npmDeps;

    installPhase = ''
      runHook preInstall
      cp -r dist "$out"
      runHook postInstall
    '';
  };
in
rustPlatform.buildRustPackage {
  pname = "monitor-hub";
  inherit version src;

  cargoHash = pin.hashes.cargoHash;

  nativeBuildInputs = [
    makeWrapper
    pkg-config
  ];
  buildInputs = [ sqlite ];

  preBuild = ''
    mkdir -p target/theme web-admin
    cp -r "${theme}/." target/theme/
    cp -r "${webAdmin}" web-admin/dist
  '';

  doCheck = false;

  postInstall = ''
    wrapProgram "$out/bin/monitor-hub" \
      --set-default TZDIR "${tzdata}/share/zoneinfo"
  '';

  passthru = {
    inherit theme;
    npmDeps = webAdmin.npmDeps;
  };

  meta = {
    description = "Lightweight self-hosted server monitoring hub";
    homepage = "https://github.com/monitor-probe/monitor";
    changelog = "https://github.com/monitor-probe/monitor/releases/tag/v${version}";
    license = lib.licenses.mit;
    mainProgram = "monitor-hub";
    platforms = lib.platforms.linux;
  };
}
