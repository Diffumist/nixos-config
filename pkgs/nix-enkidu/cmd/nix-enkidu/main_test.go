package main

import (
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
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

func TestUpdateRemovesUntrackedPins(t *testing.T) {
	t.Chdir(t.TempDir())
	if err := os.WriteFile("enkidu.toml", nil, 0644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("_src.json", []byte(`{"schemaVersion":1,"packages":{"old":{"version":"1"}}}`), 0644); err != nil {
		t.Fatal(err)
	}
	var out strings.Builder
	if run(nil, &out, os.Stderr) != 0 || run([]string{"--update"}, &out, os.Stderr) != 0 {
		t.Fatal(out.String())
	}
	pins, err := pin.LoadFile("_src.json")
	if err != nil {
		t.Fatal(err)
	}
	if len(pins.Packages) != 0 || out.String() != "Up to date\nChanges:\nold: 1 → ∅\n" {
		t.Fatalf("pins = %v, output = %q", pins.Packages, out.String())
	}
}
