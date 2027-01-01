{
  buildGoModule,
  lib,
  pin,
}:

buildGoModule (finalAttrs: {
  pname = "monbooru";
  inherit (pin) version src;
  vendorHash = pin.hashes.vendorHash;
  subPackages = [ "cmd/monbooru" ];
  env.CGO_ENABLED = 1;
  tags = [
    "sqlite_fts5"
    "sqlite_stat4"
    "sqlite_omit_load_extension"
  ];
  ldflags = [
    "-s"
    "-w"
    "-X github.com/monbooru/monbooru/internal/web.Version=v${finalAttrs.version}"
    "-X github.com/monbooru/monbooru/internal/web.RepoURL=${finalAttrs.meta.homepage}"
    "-X github.com/monbooru/monbooru/internal/web.DocURL=https://monbooru.github.io/mondocs/index.html"
  ];

  meta = {
    description = "Self-hosted image gallery with tags and perceptual similarity search";
    homepage = "https://github.com/monbooru/monbooru";
    license = lib.licenses.agpl3Only;
    mainProgram = "monbooru";
    platforms = lib.platforms.linux;
  };
})
