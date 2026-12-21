package githttp_test

import (
	"fmt"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/githttp"
)

func pktLine(s string) []byte {
	return []byte(fmt.Sprintf("%04x%s", len(s)+4, s))
}

func TestParseRefs(t *testing.T) {
	var body []byte
	body = append(body, pktLine("# service=git-upload-pack\n")...)
	body = append(body, []byte("0000")...)
	body = append(body, pktLine("ba153204992f452e6114a264ef29f5602b05c0eb HEAD\x00multi_ack symref=HEAD\n")...)
	body = append(body, pktLine("ba153204992f452e6114a264ef29f5602b05c0eb refs/heads/fix/niri-virtual-keyboard-modifiers\n")...)
	body = append(body, pktLine("4a21819f8de19cd2900dfbaf181513f195b683f7 refs/tags/v0.15.0\n")...)
	body = append(body, []byte("0000")...)

	refs, err := githttp.ParseRefs(body)
	if err != nil {
		t.Fatalf("ParseRefs: %v", err)
	}
	if len(refs) != 3 {
		t.Fatalf("got %d refs, want 3", len(refs))
	}
	if refs[1].Name != "refs/heads/fix/niri-virtual-keyboard-modifiers" || refs[1].Commit != "ba153204992f452e6114a264ef29f5602b05c0eb" {
		t.Fatalf("unexpected branch ref: %+v", refs[1])
	}
	if refs[2].Name != "refs/tags/v0.15.0" {
		t.Fatalf("unexpected tag ref: %+v", refs[2])
	}
}
