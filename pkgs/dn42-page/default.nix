{
  cacert,
  lib,
  pin,
  stdenvNoCC,
  zola,
  networkJson ? null,
}:

stdenvNoCC.mkDerivation {
  pname = "dn42-page";
  inherit (pin) version src;

  nativeBuildInputs = [
    cacert
    zola
  ];

  dontConfigure = true;

  preBuild = lib.optionalString (networkJson != null) ''
    cp ${networkJson} data/network.json
  '';

  buildPhase = ''
    runHook preBuild
    zola build --output-dir public
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    cp -r public "$out"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test -s "$out/index.html"
    test -s "$out/policy/index.html"
    test -s "$out/style.css"
    test -s "$out/app.js"
    test -s "$out/favicon.ico"
    test -s "$out/favicon-dark.ico"
    test -s "$out/favicon.svg"
    grep -q 'data-topo-root' "$out/index.html"
    grep -q 'AS4242420642' "$out/index.html"
    runHook postInstallCheck
  '';

  meta = {
    description = "Static DN42 network page for AS4242420642";
    homepage = "https://dn42.diffumist.me";
    platforms = lib.platforms.all;
  };
}
