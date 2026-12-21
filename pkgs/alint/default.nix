{
  fetchFromGitHub,
  fetchPnpmDeps,
  lib,
  makeWrapper,
  nodejs,
  pnpm_12,
  pnpmConfigHook,
  stdenv,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "alint";
  version = "0.10.0";

  src = fetchFromGitHub {
    owner = "alint-dev";
    repo = "alint";
    tag = "v${finalAttrs.version}";
    hash = "sha256-TEQ/LHnlWvjZXgsXZ4EkvKDhEVivvZk5eulhFGQ4iq0=";
  };

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    pnpm = pnpm_12;
    fetcherVersion = 4;
    hash = "sha256-VIBj8nQ+7ZglscPSAxgr+pSBbaAVd1OMrFqur9lgztw=";
  };

  nativeBuildInputs = [
    makeWrapper
    nodejs
    pnpm_12
    pnpmConfigHook
  ];

  buildPhase = ''
    runHook preBuild
    pnpm --filter @alint-js/cli... run build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    rm -rf node_modules packages/*/node_modules
    CI=true pnpm install --offline --frozen-lockfile --ignore-scripts --prod --filter @alint-js/cli...

    mkdir -p "$out/lib/alint"
    cp -a package.json node_modules "$out/lib/alint/"

    for pkg in packages/*; do
      if [ -d "$pkg/dist" ]; then
        mkdir -p "$out/lib/alint/$pkg"
        cp -a "$pkg/package.json" "$pkg/dist" "$out/lib/alint/$pkg/"
        if [ -d "$pkg/node_modules" ]; then
          cp -a "$pkg/node_modules" "$out/lib/alint/$pkg/"
        fi
        pkgName="$(node -p "JSON.parse(require('node:fs').readFileSync(process.argv[1], 'utf8')).name" "$pkg/package.json")"
        mkdir -p "$(dirname "$out/lib/alint/node_modules/$pkgName")"
        ln -srfn "$out/lib/alint/$pkg" "$out/lib/alint/node_modules/$pkgName"
      fi
    done

    makeWrapper "${lib.getExe nodejs}" "$out/bin/alint" \
      --add-flags "$out/lib/alint/packages/cli/dist/bin/index.mjs"

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/alint" --version
    "$out/bin/alint" --help >/dev/null
    node --input-type=module -e "
      import { parseSync } from '$out/lib/alint/packages/core/node_modules/oxc-parser/src-js/index.js';
      const parsed = parseSync('test.ts', 'export const x: number = 1;');
      if (parsed.errors.length !== 0) process.exit(1);
    "
    runHook postInstallCheck
  '';

  meta = {
    description = "ESLint-like agentic code analysis CLI for intent-driven, model-backed lint rules";
    homepage = "https://github.com/alint-dev/alint";
    changelog = "https://github.com/alint-dev/alint/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "alint";
    platforms = lib.platforms.linux;
  };
})
