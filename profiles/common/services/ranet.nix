{ lib, ... }:
{
  my.services.ranet.nodes = lib.mkDefault (import ./ranet-nodes.nix);
}
