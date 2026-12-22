package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestExternalManifest(t *testing.T) {
	root := t.TempDir()
	dir := filepath.Join(root, "pkgs")
	if err := os.Mkdir(dir, 0755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "flake.nix"), nil, 0644); err != nil {
		t.Fatal(err)
	}
	manifest := filepath.Join(dir, "enkidu.toml")
	if err := os.WriteFile(manifest, []byte("[demo]\nsource='github-release'\nrepo='owner/demo'"), 0644); err != nil {
		t.Fatal(err)
	}
	ctx, err := loadContext(commonFlags{manifest: manifest})
	if err != nil {
		t.Fatal(err)
	}
	if ctx.root != root || ctx.pinsPath != filepath.Join(dir, "_src.json") {
		t.Fatalf("root = %q, pins = %q", ctx.root, ctx.pinsPath)
	}
}
