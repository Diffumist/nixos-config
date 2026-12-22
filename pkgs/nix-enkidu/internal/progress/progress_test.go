package progress_test

import (
	"bytes"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/progress"
)

func TestFormatLine(t *testing.T) {
	got := progress.FormatLine("check", 14, 28, "alint, magpie +2")
	want := "check [██████████░░░░░░░░░░] 14/28 (50%)  alint, magpie +2"
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}

	done := progress.FormatLine("update", 28, 28, "")
	wantDone := "update [████████████████████] 28/28 (100%)"
	if done != wantDone {
		t.Fatalf("got %q, want %q", done, wantDone)
	}
}

func TestTrackerNonTTYIsSilent(t *testing.T) {
	var buf bytes.Buffer
	tr := progress.New(&buf, "update", 2)
	tr.Start("alint", "fetching")
	tr.Stage("alint", "FOD pnpmDeps")
	tr.Done("alint")
	tr.Start("ranet", "fetching")
	tr.Done("ranet")
	tr.Finish()

	if buf.Len() != 0 {
		t.Fatalf("expected silent non-TTY output, got %q", buf.String())
	}
}
