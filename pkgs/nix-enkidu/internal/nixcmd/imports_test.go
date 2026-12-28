package nixcmd

import (
	"maps"
	"testing"
)

func TestExternalImports(t *testing.T) {
	const module = "example.org/app"
	before := externalImports(module, []string{`package app; import "example.org/lib/a"`})
	after := externalImports(module, []string{`package app; import (
		"example.org/app/internal/local"
		alias "example.org/lib/a"
	)`})
	if before == nil || !maps.Equal(before, after) {
		t.Fatal("local imports and aliases should not change the vendor hash")
	}
	changed := externalImports(module, []string{`package app; import "example.org/lib/b"`})
	if maps.Equal(before, changed) {
		t.Fatal("importing a different package from the same dependency must invalidate the vendor hash")
	}
}
