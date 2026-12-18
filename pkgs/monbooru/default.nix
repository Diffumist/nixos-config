{
  buildGoModule,
  fetchFromGitHub,
  lib,
}:

buildGoModule (finalAttrs: {
  pname = "monbooru";
  version = "1.25.1";

  src = fetchFromGitHub {
    owner = "monbooru";
    repo = "monbooru";
    tag = "v${finalAttrs.version}";
    hash = "sha256-AIiIVaKw1VRRTWLYvaBQSdM31P69QCX0f5omlylI65M=";
  };
  vendorHash = "sha256-7529npSBAB8bgDDCYzfnwHbQthx8ZxF0LN3v83cOaFQ=";
  subPackages = [ "cmd/monbooru" ];
  env.CGO_ENABLED = 0;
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
