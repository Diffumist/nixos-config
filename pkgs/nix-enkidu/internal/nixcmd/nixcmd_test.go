package nixcmd_test

import (
	"fmt"
	"strings"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/nixcmd"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

func TestDerivationOutputHash(t *testing.T) {
	v4 := fmt.Sprintf(`{"version":4,"derivations":{"x-mod.drv":{"outputs":{"out":{"hash":%q,"method":"nar"}}}}}`, pin.ZeroSriHash)
	drvPath, got, ok, err := nixcmd.DerivationOutputHash([]byte(v4))
	if err != nil || !ok || drvPath != "/nix/store/x-mod.drv" || got != pin.ZeroSriHash {
		t.Fatalf("v4: drvPath=%q got=%q ok=%v err=%v", drvPath, got, ok, err)
	}

	v3 := fmt.Sprintf(`{"/nix/store/x-mod.drv":{"outputs":{"out":{"hash":%q}}}}`, strings.Repeat("0", 64))
	drvPath, got, ok, err = nixcmd.DerivationOutputHash([]byte(v3))
	if err != nil || !ok || drvPath != "/nix/store/x-mod.drv" || got != strings.Repeat("0", 64) {
		t.Fatalf("v3: drvPath=%q got=%q ok=%v err=%v", drvPath, got, ok, err)
	}

	nonFOD := `{"version":4,"derivations":{"a-pkg.drv":{"outputs":{"out":{"path":"y-pkg"}}}}}`
	_, _, ok, err = nixcmd.DerivationOutputHash([]byte(nonFOD))
	if err != nil || ok {
		t.Fatalf("non-fod: ok=%v err=%v", ok, err)
	}
}

func TestExtractMismatchHash(t *testing.T) {
	drvPath := "/nix/store/f9i6-ssh-mcp-go-modules.drv"
	stderr := strings.Join([]string{
		"error: hash mismatch in fixed-output derivation '/nix/store/other-dep.drv':",
		"         specified: sha256-AAAA",
		"            got:    sha256-wrong=",
		"error: hash mismatch in fixed-output derivation '\x1b[35;1m/nix/store/f9i6-ssh-mcp-go-modules.drv\x1b[0m':",
		"         specified: \x1b[35;1m" + pin.ZeroSriHash + "\x1b[0m",
		"            got:    \x1b[35;1msha256-right=\x1b[0m",
	}, "\n")

	got, ok := nixcmd.ExtractMismatchHash(stderr, drvPath)
	if !ok || got != "sha256-right=" {
		t.Fatalf("got=%q ok=%v, want sha256-right=", got, ok)
	}
	if _, ok := nixcmd.ExtractMismatchHash(stderr, "/nix/store/nope.drv"); ok {
		t.Fatal("expected no match for unrelated drv")
	}
}
