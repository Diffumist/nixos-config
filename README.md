# nixos-config

[![NixOS](https://img.shields.io/badge/NixOS-unstable-5277C3?style=flat-square&logo=nixos&logoColor=white)](https://nixos.org) [![Deploy](https://img.shields.io/badge/Deploy-Colmena-E8A317?style=flat-square)](https://github.com/nix-community/colmena) [![License](https://img.shields.io/badge/License-MIT-4CAF50?style=flat-square)](./LICENSE)

Personal multi-host NixOS flake configuration managing a desktop and a fleet of remote servers.

## Layout

| Path                 | Description                                                                    |
| -------------------- | ------------------------------------------------------------------------------ |
| `hosts/`             | Host inventory (`inventory.nix`), Colmena hive, and per-host configs           |
| `profiles/`          | Shared baselines (`base/`), opt-in roles (`roles/`), and common services/peers |
| `modules/`           | Reusable `my.*` NixOS modules (`services/`, `hardware/`, `system/`)            |
| `pkgs/` & `overlay/` | Local packages, `enkidu.toml` update manifest, and flake overlay               |
| `fn/`                | Pure Nix helper functions                                                      |
| `infra/`             | OpenTofu configurations (Cloudflare, DN42, etc.)                               |
| `tests/`             | NixOS VM / module tests                                                        |

## Usage

```bash
# Enter dev shell (colmena, sops, age, secretspec, opentofu, nix-enkidu)
nix develop

# Validate flake
nix flake check

# Build or deploy a host with Colmena
colmena build --on <host>
colmena apply --on <host>

# Check / update local package pins
nix-enkidu
nix-enkidu --update [pkg...]
```

See [`hosts/inventory.nix`](./hosts/inventory.nix) for the full host list, roles, and tags.

## License

[MIT](./LICENSE)
