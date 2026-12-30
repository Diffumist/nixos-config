package catalog_test

import (
	"os"
	"path/filepath"
	"slices"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/catalog"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

func TestManifestMatchesSrcJSON(t *testing.T) {
	// Absent inside the isolated Nix build sandbox (fileset keeps pkgs/ data out of nix-enkidu's closure).
	manifestPath := filepath.Join("..", "..", "..", "enkidu.toml")
	srcJSON := filepath.Join("..", "..", "..", "_src.json")
	if _, err := os.Stat(manifestPath); err != nil {
		t.Skip("enkidu.toml not present in sandbox")
	}

	reg, err := catalog.LoadRegistry(manifestPath)
	if err != nil {
		t.Fatalf("LoadRegistry: %v", err)
	}
	pinFile, err := pin.LoadFile(srcJSON)
	if err != nil {
		t.Fatalf("LoadFile: %v", err)
	}
	names := reg.Names()

	var jsonNames []string
	for name := range pinFile.Packages {
		jsonNames = append(jsonNames, name)
	}
	slices.Sort(jsonNames)

	if !slices.Equal(names, jsonNames) {
		t.Fatalf("enkidu.toml packages %v != _src.json keys %v", names, jsonNames)
	}
}

func TestPrivateBranch(t *testing.T) {
	const manifest = `
[demo]
private = true
domain = "git.example.org"
repo = "owner/demo"
branch = "feature/demo"
`
	if _, err := catalog.ParseRegistry([]byte(manifest + `source = "gitea-branch"`)); err != nil {
		t.Fatal(err)
	}
	if _, err := catalog.ParseRegistry([]byte(manifest + `source = "github-branch"`)); err == nil {
		t.Fatal("private on github-branch was silently ignored")
	}
}

func TestParseRegistryRejectsUnknownKeys(t *testing.T) {
	_, err := catalog.ParseRegistry([]byte(`
[demo]
source = "github-release"
repo = "owner/demo"
prelease = true
`))
	if err == nil {
		t.Fatal("expected error for unknown TOML key")
	}
}

func TestParseRegistryAcceptsBinaryExtraAndTagBinary(t *testing.T) {
	reg, err := catalog.ParseRegistry([]byte(`
[eta]
source = "github-binary"
repo = "0xfe-project/eta"
asset = "eta-host-linux-x64"
[eta.extra_assets]
tui = "eta-linux-x64.gz"

[eta-desktop]
source = "github-tag-binary"
repo = "0xfe-project/eta"
tag_prefix = "desktop-v"
asset = "eta-desktop-linux-x64.tar.gz"
`))
	if err != nil {
		t.Fatalf("ParseRegistry: %v", err)
	}
	if !slices.Equal(reg.Names(), []string{"eta", "eta-desktop"}) {
		t.Fatalf("got %v", reg.Names())
	}
}
