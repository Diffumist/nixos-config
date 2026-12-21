{
  buildNpmPackage,
  lib,
  makeWrapper,
  nodejs_24,
  pin,
  pkg-config,
  rustPlatform,
  sqlite,
  tzdata,
}:

let
  inherit (pin) version src;
  inherit (pin.meta) themeVersion themeSha256;
  inherit (pin.extra) defaultTheme;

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
    tar -xzf "${defaultTheme}" -C target/theme
    printf '%s %s\n' "${themeVersion}" "${themeSha256}" > target/theme/.pin
    cp -r "${webAdmin}" web-admin/dist
  '';

  doCheck = false;

  postInstall = ''
    wrapProgram "$out/bin/monitor-hub" \
      --set-default TZDIR "${tzdata}/share/zoneinfo"
  '';

  passthru = {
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
