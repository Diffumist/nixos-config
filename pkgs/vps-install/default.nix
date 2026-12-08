{
  cpio,
  dd-live,
  jq,
  openssh,
  secretspec,
  sops,
  writeShellApplication,
  zstd,
}:
writeShellApplication {
  name = "vps-install";
  runtimeEnv.DD_LIVE = "${dd-live}";
  runtimeInputs = [
    cpio
    jq
    openssh
    secretspec
    sops
    zstd
  ];
  text = builtins.readFile ./vps-install.sh;
}
