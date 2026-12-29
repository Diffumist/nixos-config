{
  buildGoModule,
  lib,
  pin,
}:

buildGoModule {
  pname = "tgfetch-bot";
  inherit (pin) version src;

  vendorHash = pin.hashes.vendorHash;
  subPackages = [ "cmd/tgfetch_bot" ];

  env.CGO_ENABLED = 0;

  ldflags = [
    "-s"
    "-w"
  ];

  meta = {
    description = "Telegram message media downloader bot powered by gotd/td";
    homepage = "https://git.418.cat/DiftLab/tgfetch_bot";
    license = lib.licenses.agpl3Only;
    mainProgram = "tgfetch_bot";
    platforms = lib.platforms.linux;
  };
}
