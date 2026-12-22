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
	pinned := reg.PinnedNames()

	var jsonNames []string
	for name := range pinFile.Packages {
		jsonNames = append(jsonNames, name)
	}
	slices.Sort(jsonNames)

	if !slices.Equal(pinned, jsonNames) {
		t.Fatalf("enkidu.toml pinned packages %v != _src.json keys %v", pinned, jsonNames)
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

func TestRenderAssetTemplate(t *testing.T) {
	got := catalog.RenderAssetTemplate("concord-v{version_dot}-{version}.tar.gz", "0.1.1+3")
	want := "concord-v0.1.1.3-0.1.1+3.tar.gz"
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
}

func TestParseFODSpecs(t *testing.T) {
	specs, err := catalog.ParseFODSpecs([]string{"cargo", "gomod", "npm", "pnpm", "customHash=unwrapped.deps"})
	if err != nil {
		t.Fatalf("ParseFODSpecs: %v", err)
	}
	if len(specs) != 5 || specs[0].Subpath != "cargoDeps.vendorStaging" || specs[4].HashName != "customHash" || specs[4].Subpath != "unwrapped.deps" {
		t.Fatalf("unexpected specs: %+v", specs)
	}
	if _, err := catalog.ParseFODSpecs([]string{"unknown"}); err == nil {
		t.Fatal("expected error for unknown FOD spec")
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
