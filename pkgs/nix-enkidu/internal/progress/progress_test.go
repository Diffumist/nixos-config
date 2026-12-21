package progress_test

import (
	"bytes"
	"strings"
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

func TestTrackerNonTTYLogsOnlyDetails(t *testing.T) {
	var buf bytes.Buffer
	tr := progress.New(&buf, "update", 2)
	tr.Start("alint", "fetching")
	tr.Stage("alint", "resolving pnpmDeps")
	tr.Done("alint", "0.10.0 -> 0.11.0")
	tr.Start("ranet", "fetching")
	tr.Done("ranet", "")
	tr.Finish()

	got := buf.String()
	want := "[1/2] alint: 0.10.0 -> 0.11.0\n"
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
	if strings.Contains(got, "\r") {
		t.Fatalf("non-TTY output should not contain CR: %q", got)
	}
}
