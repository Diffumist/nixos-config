package catalog_test

import (
	"os"
	"path/filepath"
	"slices"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/catalog"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

func TestRegistryMatchesSrcJSON(t *testing.T) {
	// Absent inside the isolated Nix build sandbox (fileset keeps _src.json out of nix-enkidu's closure).
	srcJSON := filepath.Join("..", "..", "..", "_src.json")
	if _, err := os.Stat(srcJSON); err != nil {
		t.Skip("_src.json not present in sandbox")
	}

	pinFile, err := pin.LoadFile(srcJSON)
	if err != nil {
		t.Fatalf("LoadFile: %v", err)
	}
	reg := catalog.DefaultRegistry()
	pinned := reg.PinnedNames()

	var jsonNames []string
	for name := range pinFile.Packages {
		jsonNames = append(jsonNames, name)
	}
	slices.Sort(jsonNames)

	if !slices.Equal(pinned, jsonNames) {
		t.Fatalf("registry pinned packages %v != _src.json keys %v", pinned, jsonNames)
	}
}

func TestParseWebThemePin(t *testing.T) {
	const sha = "4b8bdb0464daacddf473cec30056d45a56035ff795f9cc3b388ce26718b946b8"
	ver, gotSha, err := catalog.ParseWebThemePin("v1.5.0 " + sha + "\n")
	if err != nil {
		t.Fatalf("ParseWebThemePin: %v", err)
	}
	if ver != "v1.5.0" || gotSha != sha {
		t.Fatalf("got (%q, %q)", ver, gotSha)
	}
	if _, _, err := catalog.ParseWebThemePin("v1.5.0 not-a-sha"); err == nil {
		t.Fatal("expected error for invalid sha256")
	}
}

func TestValidateCloudflareIPs(t *testing.T) {
	valid := []byte(`{"success":true,"result":{"ipv4_cidrs":["1.1.1.0/24"],"ipv6_cidrs":["2606:4700::/32"],"etag":"abcdef1234567890"}}`)
	etag, formatted, err := catalog.ValidateCloudflareIPs(valid)
	if err != nil {
		t.Fatalf("ValidateCloudflareIPs: %v", err)
	}
	if etag != "abcdef1234567890" || len(formatted) == 0 {
		t.Fatalf("unexpected result: etag=%q len=%d", etag, len(formatted))
	}
	if _, _, err := catalog.ValidateCloudflareIPs([]byte(`{"success":false,"result":{}}`)); err == nil {
		t.Fatal("expected validation error")
	}
}

func TestFormatVersionChange(t *testing.T) {
	if got := catalog.FormatVersionChange("alint", "0.10.0", "0.11.0"); got != "alint: 0.10.0 → 0.11.0" {
		t.Fatalf("got %q", got)
	}
	if got := catalog.FormatVersionChange("alint", "", "0.11.0"); got != "alint: ∅ → 0.11.0" {
		t.Fatalf("got %q", got)
	}

	formatted := catalog.FormatChanges([]catalog.Change{
		{Name: "alint", Line: "alint: 0.10.0 → 0.11.0", NoteURL: "https://github.com/alint-dev/alint/releases/tag/v0.11.0"},
		{Name: "cloudflare-ip-ranges", Line: "cloudflare-ip-ranges: etag-a → etag-b"},
	})
	want := "Changes:\nalint: 0.10.0 → 0.11.0\ncloudflare-ip-ranges: etag-a → etag-b\n\nRelease notes:\nalint: https://github.com/alint-dev/alint/releases/tag/v0.11.0"
	if formatted != want {
		t.Fatalf("got:\n%s\nwant:\n%s", formatted, want)
	}
}
