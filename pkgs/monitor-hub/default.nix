{
  buildNpmPackage,
  curl,
  fetchFromGitHub,
  fetchurl,
  gitMinimal,
  gnused,
  lib,
  makeWrapper,
  nix-update,
  nodejs_24,
  pkg-config,
  rustPlatform,
  sqlite,
  tzdata,
  writeShellApplication,
}:

let
  version = "1.6.1";
  # Must match web-theme.pin in monitor-probe/monitor.
  themeVersion = "v1.5.0";
  themeSha256 = "4b8bdb0464daacddf473cec30056d45a56035ff795f9cc3b388ce26718b946b8";

  src = fetchFromGitHub {
    owner = "monitor-probe";
    repo = "monitor";
    tag = "v${version}";
    hash = "sha256-ulnbhoAoatWDKWfCs6pCBbNLZVMiMs94/9/pjAt/9y0=";
  };

  defaultTheme = fetchurl {
    url = "https://github.com/monitor-probe/monitor-theme-default/releases/download/${themeVersion}/theme.tar.gz";
    sha256 = themeSha256;
  };

  webAdmin = buildNpmPackage {
    pname = "monitor-hub-web-admin";
    inherit version src;
    sourceRoot = "${src.name}/web-admin";
    nodejs = nodejs_24;
    npmDepsFetcherVersion = 2;
    npmDepsHash = "sha256-Hc3y8X2UhHaQEbsdovZvTmXWOCb5AgCWONXLKRoNw/g=";

    installPhase = ''
      runHook preInstall
      cp -r dist "$out"
      runHook postInstall
    '';
  };

  updateScript = writeShellApplication {
    name = "update-monitor-hub";
    runtimeInputs = [
      curl
      gitMinimal
      gnused
      nix-update
    ];
    text = ''
      repo_root="$(git rev-parse --show-toplevel)"
      target="$repo_root/pkgs/monitor-hub/default.nix"

      nix-update --flake monitor-hub

      new_version="$(sed -n 's/^[[:space:]]*version = "\([^"]*\)";$/\1/p' "$target" | head -n1)"
      pin="$(curl -fsSL --retry 3 "https://raw.githubusercontent.com/monitor-probe/monitor/v$new_version/web-theme.pin")"
      read -r theme_tag theme_sha <<< "$pin"
      [[ -n "$theme_tag" && "$theme_sha" =~ ^[0-9a-f]{64}$ ]]

      sed -i \
        -e "s|^\([[:space:]]*themeVersion = \)\"[^\"]*\";|\1\"$theme_tag\";|" \
        -e "s|^\([[:space:]]*themeSha256 = \)\"[^\"]*\";|\1\"$theme_sha\";|" \
        "$target"
    '';
  };
in
rustPlatform.buildRustPackage {
  pname = "monitor-hub";
  inherit version src;

  cargoHash = "sha256-CeEsGuNC5V6Vzl74+DS+qBykm20SshyqKk2if7iUEIA=";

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
    updateScript = lib.getExe updateScript;
    nixUpdateUseUpdateScript = true;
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
