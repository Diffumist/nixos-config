{
  buildNpmPackage,
  nodejs_24,
  pin,
}:

buildNpmPackage {
  pname = "diffumist-home";
  inherit (pin) version src;
  nodejs = nodejs_24;
  npmDepsFetcherVersion = 2;
  npmDepsHash = pin.hashes.npmDeps;
  env.ASTRO_TELEMETRY_DISABLED = "1";

  installPhase = ''
    runHook preInstall
    cp -r dist "$out"
    runHook postInstall
  '';
}
