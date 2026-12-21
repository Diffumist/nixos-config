package pin_test

import (
	"path/filepath"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

func TestSriFromHexAndParse(t *testing.T) {
	const (
		emptyHex = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
		emptySri = "sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU="
	)
	got, err := pin.SriFromHex(emptyHex)
	if err != nil {
		t.Fatalf("SriFromHex: %v", err)
	}
	if got != emptySri {
		t.Fatalf("got %q, want %q", got, emptySri)
	}
	parsed, err := pin.ParseSriHash(got)
	if err != nil {
		t.Fatalf("ParseSriHash: %v", err)
	}
	if parsed != emptySri {
		t.Fatalf("parsed %q, want %q", parsed, emptySri)
	}
	if _, err := pin.ParseSriHash("md5-abc"); err == nil {
		t.Fatal("expected error for non-sha256 SRI hash")
	}
}

func TestWriteAtomicIdempotent(t *testing.T) {
	target := filepath.Join(t.TempDir(), "pins.json")
	payload := []byte("{\"schemaVersion\":1}\n")

	changed, err := pin.WriteAtomic(target, payload)
	if err != nil || !changed {
		t.Fatalf("first write: changed=%v err=%v", changed, err)
	}
	changed, err = pin.WriteAtomic(target, payload)
	if err != nil || changed {
		t.Fatalf("second identical write: changed=%v err=%v", changed, err)
	}
}
