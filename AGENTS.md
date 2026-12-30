# AGENTS.md

Flake-based multi-host NixOS repo: `hawkpoint-lap` (local Niri + Noctalia + Home Manager desktop) and a remote VPS/server fleet (some DN42 nodes).

## Layout & Conventions

- `hosts/inventory.nix` lists hosts, roles, tags and per-host modules. `hosts/default.nix` validates the inventory and assembles NixOS configurations and CI targets. `hosts/colmena.nix` defines the deployment hive and key uploads.
- `profiles/base/server.nix` & `profiles/roles/`: shared server baseline vs opt-in roles (`container`, `dn42`). Keep optional server behavior in explicit roles rather than the baseline.
- `modules/default.nix`: repo-local `my.*` modules. Extract a shared module under `modules/{services,hardware}` when >=2 hosts need it; keep single-host config under `hosts/<host>`.
- `fn/helpers`: pure helpers exposed via `specialArgs.helpers`.
- `pkgs/default.nix` & `overlay/default.nix`: auto-import local packages from `pkgs/*`.

## Deployment (Colmena)

Uses Colmena (not `deploy-rs`), defaulting to local build + push closure (`buildOnTarget = true` or `--build-on-target` to build on target). There is no `magicRollback` / `autoRollback`, so treat SSH, firewall/nftables, networkd, bootloader, kernel, and disko changes carefully.

```bash
colmena apply --on <host> -p 8
colmena build --on <host>
nix build .#nixosConfigurations.<host>.config.system.build.toplevel
nix flake check
```

## Secrets

Managed via `secretspec` (`secretspec-nix`) backed by SOPS in the sibling repo `../nixos-secrets` (not `sops-nix`, not a flake input):

- Default providers: `sops-host` (`../nixos-secrets/hosts/<host>/secrets.yaml`) and `sops-common` (`../nixos-secrets/profiles/common/secrets/server.yaml`).
- Edit inside `../nixos-secrets`:
  ```bash
  SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt sops hosts/<host>/secrets.yaml
  ```
- Colmena exports and uploads `/run/keys/secretspec.json` pre-activation; no `nix flake update` is needed after editing secrets.

## Services & Networking

- **DN42**: mesh topology lives in `profiles/common/services/dn42.nix` and `dn42-nodes.nix`; external peers live one-per-file in `profiles/common/services/peers/<node>/<peer>.nix` (`<node>` is the first label of the endpoint, e.g. `sjc-0`). Adding an external peer usually only adds one file there.
- **ranet (`my.services.ranet`)**: `modules/services/ranet.nix` implements the strongSwan management mesh. `profiles/common/services/ranet.nix` loads `ranet-nodes.nix`. A host joins when its `nodes` entry has a `publicKey` and its secrets hold `ranet_private_key`. Redeploy every enrolled host after changing `nodes`.
- **go-away (`my.services.go-away`)**: single-instance loopback proxy; use its read-only `caddyProxy` in protected vhosts and route non-browser paths directly to the backend.

## Local Packages & Checks

- `nix-enkidu [pkg...]` checks packages declared in `pkgs/enkidu.toml` and exits 3 when updates are available. Use `nix-enkidu --update [--force] [pkg...]` or `nix run .#nix-enkidu -- --update [pkg...]` to write `pkgs/_src.json`. Only updates without package arguments remove pins absent from the manifest.
- For private Forgejo/Gitea branches, set `private = true` on a `gitea-branch` entry and run `nix-enkidu --update <pkg>`. The updater and cold Nix evaluations use Nix's `netrc-file` (`machine <domain> login <user> password <read-token>`). The flake-update workflow accepts the same file contents as the optional `ENKIDU_NETRC` Actions secret.
- Extra verification beyond building/evaluating touched hosts:
  - DN42 / Bird: parse-check the generated Bird config.
  - `sing-box`: validate decrypted config with `sing-box check`.
  - `ranet`: `nix-build tests/ranet.nix`.
- Closure & derivation inspection (`nix-tree-rs` / `nix-diff-rs` on `hawkpoint-lap`):
  - `nix-tree` (`--derivation`, `--diff <old> <new>`): inspect dependency trees, closure sizes, and size-sorted closure diffs.
  - `nix-diff` (`--depth <N>`): explain why two derivations, store paths, or flake outputs differ.

## Docs Lookup

For Nix/NixOS packages, options, and nixpkgs PRs, prefer `nh search` (`packages`, `options`, `prs`, with `--json` when useful) before upstream docs, `deepwiki`, or `context7`.
