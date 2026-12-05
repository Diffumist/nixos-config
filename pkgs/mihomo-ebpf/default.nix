{
  buildGoModule,
  fetchFromGitHub,
  lib,
  ...
}:

buildGoModule (finalAttrs: {
  pname = "mihomo-ebpf";
  version = "0-unstable-2026-11-08";

  src = fetchFromGitHub {
    owner = "liuran001";
    repo = "mihomo";
    rev = "574c6db4a5dbbb16a262ce382c78fce7d5c5a780";
    hash = "sha256-eQ2C9qT0tL0URlqAmIOn19KptPDz8RJ6oa68qNeggwQ=";
  };

  vendorHash = "sha256-uwzl8I24ZiugyYvHDYVOc55yntPYlcr+u5xFzuBfTx4=";

  subPackages = [ "." ];

  env.CGO_ENABLED = 0;

  tags = [
    "with_gvisor"
    "with_ebpf"
  ];

  ldflags = [
    "-s"
    "-w"
    "-X github.com/metacubex/mihomo/constant.Version=alpha-smart-574c6db-ebpf"
  ];

  # Tests require network access and privileged BPF/netns capabilities.
  doCheck = false;

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    "$out/bin/mihomo" -v | grep -F "alpha-smart-574c6db-ebpf"

    runHook postInstallCheck
  '';

  meta = {
    description = "Mihomo fork with Smart policy group and Linux eBPF transparent proxy inbound";
    homepage = "https://github.com/liuran001/mihomo";
    license = lib.licenses.gpl3Only;
    mainProgram = "mihomo";
    platforms = lib.platforms.linux;
  };
})
