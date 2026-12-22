package githttp

import (
	"bytes"
	"fmt"
	"strconv"
	"strings"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/httpx"
)

const (
	pktLengthBytes   = 4
	gitSHA1HexLength = 40
)

type Ref struct {
	Commit string
	Name   string
}

func FetchRefs(repoURL string) ([]Ref, error) {
	url := strings.TrimSuffix(repoURL, "/") + ".git/info/refs?service=git-upload-pack"
	body, err := httpx.Get(url)
	if err != nil {
		return nil, fmt.Errorf("fetch git refs for %s: %w", repoURL, err)
	}
	return ParseRefs(body)
}

func ResolveRef(repoURL, refName string) (string, error) {
	refs, err := FetchRefs(repoURL)
	if err != nil {
		return "", err
	}
	for _, ref := range refs {
		if ref.Name == refName {
			return ref.Commit, nil
		}
	}
	return "", fmt.Errorf("ref %q not found in %s", refName, repoURL)
}

// ParseRefs parses a Git Smart HTTP protocol v0 ref advertisement made of pkt-lines.
func ParseRefs(body []byte) ([]Ref, error) {
	var refs []Ref
	for len(body) > 0 {
		if len(body) < pktLengthBytes {
			return nil, fmt.Errorf("truncated pkt-line length in git ref advertisement")
		}
		pktLen, err := strconv.ParseInt(string(body[:pktLengthBytes]), 16, 0)
		if err != nil {
			return nil, fmt.Errorf("invalid hex pkt-line length %q: %w", string(body[:pktLengthBytes]), err)
		}
		if pktLen == 0 {
			body = body[pktLengthBytes:]
			continue
		}
		if int(pktLen) < pktLengthBytes || int(pktLen) > len(body) {
			return nil, fmt.Errorf("invalid pkt-line length %d", pktLen)
		}
		line := body[pktLengthBytes:pktLen]
		body = body[pktLen:]
		if bytes.HasPrefix(line, []byte("#")) {
			continue
		}
		if nul := bytes.IndexByte(line, 0); nul >= 0 {
			line = line[:nul]
		}
		commit, name, ok := strings.Cut(strings.TrimRight(string(line), "\r\n"), " ")
		if !ok {
			continue
		}
		if !isHexOID(commit) {
			return nil, fmt.Errorf("invalid commit OID %q for ref %q", commit, name)
		}
		refs = append(refs, Ref{Commit: commit, Name: name})
	}
	return refs, nil
}

func isHexOID(s string) bool {
	if len(s) != gitSHA1HexLength {
		return false
	}
	for i := range len(s) {
		c := s[i]
		isHex := (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
		if !isHex {
			return false
		}
	}
	return true
}
