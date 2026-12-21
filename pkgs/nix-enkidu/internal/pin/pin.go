package pin

import (
	"bytes"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
)

const (
	SchemaVersion = 1
	RelativePath  = "pkgs/_src.json"
	SriPrefix     = "sha256-"
	ZeroSriHash   = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
)

type File struct {
	SchemaVersion int            `json:"schemaVersion"`
	Packages      map[string]Pin `json:"packages"`
}

type Pin struct {
	Version string            `json:"version"`
	Src     *Source           `json:"src,omitempty"`
	Sources map[string]Source `json:"sources,omitempty"`
	Extra   map[string]Source `json:"extra,omitempty"`
	Hashes  map[string]string `json:"hashes,omitempty"`
	Meta    map[string]string `json:"meta,omitempty"`
}

type Source struct {
	Fetcher string `json:"fetcher"`
	Domain  string `json:"domain,omitempty"`
	Owner   string `json:"owner,omitempty"`
	Repo    string `json:"repo,omitempty"`
	Tag     string `json:"tag,omitempty"`
	Rev     string `json:"rev,omitempty"`
	URL     string `json:"url,omitempty"`
	Hash    string `json:"hash,omitempty"`
	Sha256  string `json:"sha256,omitempty"`
}

func (p Pin) Clone() Pin {
	out := Pin{
		Version: p.Version,
	}
	if p.Src != nil {
		src := *p.Src
		out.Src = &src
	}
	if len(p.Sources) > 0 {
		out.Sources = make(map[string]Source, len(p.Sources))
		for k, v := range p.Sources {
			out.Sources[k] = v
		}
	}
	if len(p.Extra) > 0 {
		out.Extra = make(map[string]Source, len(p.Extra))
		for k, v := range p.Extra {
			out.Extra[k] = v
		}
	}
	if len(p.Hashes) > 0 {
		out.Hashes = make(map[string]string, len(p.Hashes))
		for k, v := range p.Hashes {
			out.Hashes[k] = v
		}
	}
	if len(p.Meta) > 0 {
		out.Meta = make(map[string]string, len(p.Meta))
		for k, v := range p.Meta {
			out.Meta[k] = v
		}
	}
	return out
}

func (p Pin) Equal(other Pin) bool {
	return reflect.DeepEqual(p, other)
}

func (p Pin) Commit() string {
	if p.Src == nil {
		return ""
	}
	return p.Src.Rev
}

func ParseSriHash(raw string) (string, error) {
	encoded, ok := strings.CutPrefix(raw, SriPrefix)
	if !ok {
		return "", fmt.Errorf("expected SRI hash starting with %q, got %q", SriPrefix, raw)
	}
	digest, err := base64.StdEncoding.DecodeString(encoded)
	if err != nil {
		return "", fmt.Errorf("invalid base64 in SRI hash %q: %w", raw, err)
	}
	if len(digest) != 32 {
		return "", fmt.Errorf("expected 32-byte SHA-256 digest in %q, got %d bytes", raw, len(digest))
	}
	return SriPrefix + base64.StdEncoding.EncodeToString(digest), nil
}

func SriFromHex(raw string) (string, error) {
	if len(raw) != 64 {
		return "", fmt.Errorf("expected 64 hex chars, got %d", len(raw))
	}
	digest, err := hex.DecodeString(raw)
	if err != nil {
		return "", fmt.Errorf("invalid hex sha256 %q: %w", raw, err)
	}
	return SriPrefix + base64.StdEncoding.EncodeToString(digest), nil
}

func LoadFile(path string) (*File, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("read %s: %w", path, err)
	}
	var file File
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&file); err != nil {
		return nil, fmt.Errorf("parse %s: %w", path, err)
	}
	if file.SchemaVersion != SchemaVersion {
		return nil, fmt.Errorf("unsupported schemaVersion %d in %s, expected %d", file.SchemaVersion, path, SchemaVersion)
	}
	if file.Packages == nil {
		file.Packages = make(map[string]Pin)
	}
	return &file, nil
}

func MarshalPretty(value any) ([]byte, error) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if err := enc.Encode(value); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

func WriteAtomic(path string, content []byte) (bool, error) {
	if current, err := os.ReadFile(path); err == nil && bytes.Equal(current, content) {
		return false, nil
	}
	dir := filepath.Dir(path)
	tmp, err := os.CreateTemp(dir, "."+filepath.Base(path)+".tmp-*")
	if err != nil {
		return false, fmt.Errorf("create temp file in %s: %w", dir, err)
	}
	tmpPath := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpPath)
		}
	}()
	if _, err := tmp.Write(content); err != nil {
		_ = tmp.Close()
		return false, fmt.Errorf("write temp file for %s: %w", path, err)
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return false, fmt.Errorf("sync temp file for %s: %w", path, err)
	}
	if err := tmp.Close(); err != nil {
		return false, fmt.Errorf("close temp file for %s: %w", path, err)
	}
	if err := os.Chmod(tmpPath, 0o644); err != nil {
		return false, fmt.Errorf("chmod temp file for %s: %w", path, err)
	}
	if err := os.Rename(tmpPath, path); err != nil {
		return false, fmt.Errorf("rename temp file to %s: %w", path, err)
	}
	cleanup = false
	return true, nil
}
