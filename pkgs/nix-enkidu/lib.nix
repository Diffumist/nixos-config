{ lib }:

let
  mkFetch =
    pkgs: spec:
    if spec.fetcher == "github" then
      pkgs.fetchFromGitHub (
        {
          inherit (spec) owner repo hash;
        }
        // lib.optionalAttrs (spec ? tag) { inherit (spec) tag; }
        // lib.optionalAttrs (spec ? rev) { inherit (spec) rev; }
      )
    else if spec.fetcher == "gitea" then
      pkgs.fetchFromGitea {
        inherit (spec)
          domain
          owner
          repo
          rev
          hash
          ;
      }
    else if spec.fetcher == "url" then
      pkgs.fetchurl (
        {
          inherit (spec) url;
        }
        // lib.optionalAttrs (spec ? hash) { inherit (spec) hash; }
        // lib.optionalAttrs (spec ? sha256) { inherit (spec) sha256; }
      )
    else
      throw "Unsupported pin fetcher: ${spec.fetcher}";

  mkPin =
    pkgs: raw:
    {
      inherit (raw) version;
      hashes = raw.hashes or { };
      meta = raw.meta or { };
    }
    // lib.optionalAttrs (raw ? src) { src = mkFetch pkgs raw.src; }
    // lib.optionalAttrs (raw ? sources) {
      sources = lib.mapAttrs (_: mkFetch pkgs) raw.sources;
    }
    // lib.optionalAttrs (raw ? extra) {
      extra = lib.mapAttrs (_: mkFetch pkgs) raw.extra;
    };

  loadPins = path: (builtins.fromJSON (builtins.readFile path)).packages;
in
{
  inherit loadPins mkPin;
}
