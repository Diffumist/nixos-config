package main

import (
	"io"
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
	ctx, err := loadContext(manifest, "")
	if err != nil {
		t.Fatal(err)
	}
	if ctx.root != root || ctx.pinsPath != filepath.Join(dir, "_src.json") {
		t.Fatalf("root = %q, pins = %q", ctx.root, ctx.pinsPath)
	}
}

func TestRunModes(t *testing.T) {
	t.Chdir(t.TempDir())
	if err := os.WriteFile("enkidu.toml", nil, 0644); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		args []string
		want int
	}{
		{nil, 0},
		{[]string{"--force"}, 2},
		{[]string{"--eval-expr", "{}"}, 2},
		{[]string{"--update", "--force", "--eval-expr", "{}"}, 0},
		{[]string{"unknown-package"}, 1},
	} {
		if got := run(tc.args, io.Discard, io.Discard); got != tc.want {
			t.Errorf("run(%q) = %d, want %d", tc.args, got, tc.want)
		}
	}
}
