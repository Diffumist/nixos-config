{
  kernelPackages ? linuxPackages_latest,
  linuxPackages_latest,
  lib,
  stdenv,
}:

let
  inherit (kernelPackages) kernel;
  kdir = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";
in
stdenv.mkDerivation {
  pname = "uniwill-laptop-wujie14x";
  version = kernel.version;

  src = kernel.src;
  patches = [
    ./0001-platform-x86-uniwill-add-mechrevo-wujie14xa.patch
    ./0002-platform-x86-uniwill-wujie14x-charge-limit-quirk.patch
    ./0003-platform-x86-uniwill-wujie14x-platform-profile.patch
  ];
  nativeBuildInputs = kernel.moduleBuildDependencies;

  unpackPhase = ''
    runHook preUnpack
    if [ -d "${kernel.src}" ]; then
      mkdir -p drivers/platform/x86
      cp -r "${kernel.src}/drivers/platform/x86/uniwill" drivers/platform/x86/
    else
      tar --strip-components=1 -xf "${kernel.src}" --wildcards '*/drivers/platform/x86/uniwill/*'
    fi
    chmod -R u+w drivers/platform/x86/uniwill
    runHook postUnpack
  '';

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    make -C "${kdir}" \
      M="$PWD/drivers/platform/x86/uniwill" \
      CONFIG_UNIWILL_LAPTOP=m \
      ${lib.escapeShellArgs kernelPackages.kernelModuleMakeFlags} \
      modules
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    make -C "${kdir}" \
      M="$PWD/drivers/platform/x86/uniwill" \
      CONFIG_UNIWILL_LAPTOP=m \
      INSTALL_MOD_PATH="$out" \
      INSTALL_MOD_DIR=updates \
      ${lib.escapeShellArgs kernelPackages.kernelModuleMakeFlags} \
      modules_install
    runHook postInstall
  '';

  meta = {
    description = "In-tree uniwill-laptop module patched with MECHREVO WUJIE14XA DMI entry";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
  };
}
