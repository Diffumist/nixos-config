package nixcmd

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path"
	"regexp"
	"strings"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

const (
	evalInputEnv   = "NIX_ENKIDU_INPUT"
	mismatchPrefix = "hash mismatch in fixed-output derivation '"
	errorTailLines = 20
)

var ansiEscapeRe = regexp.MustCompile(`\x1b\[[0-9;]*[a-zA-Z]`)

func PrefetchURL(url string) (string, error) {
	return runPrefetch("store", "prefetch-file", "--json", url)
}

func PrefetchGitHubTag(owner, repo, tag string) (string, error) {
	url := fmt.Sprintf("https://github.com/%s/%s/archive/refs/tags/%s.tar.gz", owner, repo, tag)
	return runPrefetch("store", "prefetch-file", "--unpack", "--name", "source", "--json", url)
}

func PrefetchGiteaRev(domain, owner, repo, rev string) (string, error) {
	url := fmt.Sprintf("https://%s/%s/%s/archive/%s.tar.gz", domain, owner, repo, rev)
	return runPrefetch("store", "prefetch-file", "--unpack", "--name", "source", "--json", url)
}

func runPrefetch(args ...string) (string, error) {
	var stdout, stderr bytes.Buffer
	cmd := exec.Command("nix", args...)
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("nix %s failed: %s", strings.Join(args, " "), tailLines(stderr.Bytes()))
	}
	var parsed struct {
		Hash string `json:"hash"`
	}
	if err := json.Unmarshal(stdout.Bytes(), &parsed); err != nil {
		return "", fmt.Errorf("parse nix store prefetch-file JSON: %w", err)
	}
	return pin.ParseSriHash(parsed.Hash)
}

func EvalPackageDrvPath(root, pkgName string, candidate pin.Pin) (string, error) {
	args := struct {
		Pkg string  `json:"pkg"`
		Pin pin.Pin `json:"pin"`
	}{
		Pkg: pkgName,
		Pin: candidate,
	}
	body := `
let
  pkgs = flake.legacyPackages.${builtins.currentSystem};
  localPkgs = import (input.root + "/pkgs") { inherit (pkgs) lib; };
  pin = localPkgs.mkPin pkgs args.pin;
  pkg = pkgs.${args.pkg}.override { inherit pin; };
in
pkg.drvPath
`
	var drvPath string
	if err := evalFlake(root, args, body, &drvPath); err != nil {
		return "", fmt.Errorf("evaluate %s.drvPath: %w", pkgName, err)
	}
	return drvPath, nil
}

func ComputeFODHash(root, pkgName, hashName, subpath string, candidate pin.Pin) (string, error) {
	probe := candidate.Clone()
	if probe.Hashes == nil {
		probe.Hashes = make(map[string]string)
	}
	probe.Hashes[hashName] = pin.ZeroSriHash

	args := struct {
		Pkg     string  `json:"pkg"`
		Subpath string  `json:"subpath"`
		Pin     pin.Pin `json:"pin"`
	}{
		Pkg:     pkgName,
		Subpath: subpath,
		Pin:     probe,
	}
	body := `
let
  pkgs = flake.legacyPackages.${builtins.currentSystem};
  localPkgs = import (input.root + "/pkgs") { inherit (pkgs) lib; };
  pin = localPkgs.mkPin pkgs args.pin;
  pkg = pkgs.${args.pkg}.override { inherit pin; };
in
pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." args.subpath) pkg
`
	tmpPath, expr, err := prepareFlakeExpr(root, args, body)
	if err != nil {
		return "", err
	}
	defer os.Remove(tmpPath)
	env := append(os.Environ(), evalInputEnv+"="+tmpPath)

	showCmd := exec.Command("nix", "derivation", "show", "--impure", "--expr", expr)
	showCmd.Env = env
	var showOut, showErr bytes.Buffer
	showCmd.Stdout = &showOut
	showCmd.Stderr = &showErr
	if err := showCmd.Run(); err != nil {
		return "", fmt.Errorf("nix derivation show %s.%s failed:\n%s", pkgName, subpath, tailLines(showErr.Bytes()))
	}
	drvPath, outputHash, ok, err := DerivationOutputHash(showOut.Bytes())
	if err != nil {
		return "", err
	}
	if !ok {
		return "", fmt.Errorf("%s.%s (%s) is not a fixed-output derivation", pkgName, subpath, drvPath)
	}
	if !isZeroHash(outputHash) {
		return "", fmt.Errorf("%s.%s kept hash %q after overriding %s", pkgName, subpath, outputHash, hashName)
	}

	buildCmd := exec.Command("nix", "build", "--no-link", "--log-format", "raw", "--impure", "--expr", expr)
	buildCmd.Env = env
	var buildErr bytes.Buffer
	buildCmd.Stderr = &buildErr
	if err := buildCmd.Run(); err == nil {
		return "", fmt.Errorf("%s.%s unexpectedly built with fake zero hash", pkgName, subpath)
	}
	got, ok := ExtractMismatchHash(buildErr.String(), drvPath)
	if !ok {
		return "", fmt.Errorf("no hash mismatch for %s in nix build output:\n%s", drvPath, tailLines(buildErr.Bytes()))
	}
	return pin.ParseSriHash(got)
}

func prepareFlakeExpr(root string, args any, body string) (string, string, error) {
	payload := struct {
		Root string `json:"root"`
		Args any    `json:"args"`
	}{
		Root: root,
		Args: args,
	}
	encoded, err := json.Marshal(payload)
	if err != nil {
		return "", "", fmt.Errorf("marshal nix eval input: %w", err)
	}
	tmp, err := os.CreateTemp("", "nix-enkidu-eval-*.json")
	if err != nil {
		return "", "", fmt.Errorf("create temp eval input: %w", err)
	}
	tmpPath := tmp.Name()
	if _, err := tmp.Write(encoded); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmpPath)
		return "", "", fmt.Errorf("write temp eval input: %w", err)
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(tmpPath)
		return "", "", fmt.Errorf("close temp eval input: %w", err)
	}

	expr := fmt.Sprintf(`let
  input = builtins.fromJSON (builtins.readFile (builtins.getEnv %q));
  flake = builtins.getFlake input.root;
  args = input.args;
in
%s`, evalInputEnv, body)
	return tmpPath, expr, nil
}

func evalFlake(root string, args any, body string, out any) error {
	tmpPath, expr, err := prepareFlakeExpr(root, args, body)
	if err != nil {
		return err
	}
	defer os.Remove(tmpPath)

	cmd := exec.Command("nix", "eval", "--json", "--impure", "--expr", expr)
	cmd.Env = append(os.Environ(), evalInputEnv+"="+tmpPath)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("nix eval failed:\n%s", tailLines(stderr.Bytes()))
	}
	if err := json.Unmarshal(stdout.Bytes(), out); err != nil {
		return fmt.Errorf("parse nix eval JSON: %w", err)
	}
	return nil
}

// DerivationOutputHash extracts the derivation path and single output hash from `nix derivation show` (v4 or legacy v3).
func DerivationOutputHash(show []byte) (string, string, bool, error) {
	var parsed map[string]json.RawMessage
	if err := json.Unmarshal(show, &parsed); err != nil {
		return "", "", false, fmt.Errorf("parse nix derivation show JSON: %w", err)
	}
	derivations := parsed
	if rawDrvs, ok := parsed["derivations"]; ok {
		var nested map[string]json.RawMessage
		if err := json.Unmarshal(rawDrvs, &nested); err != nil {
			return "", "", false, fmt.Errorf("parse derivations map: %w", err)
		}
		derivations = nested
	}
	if len(derivations) != 1 {
		return "", "", false, fmt.Errorf("expected 1 derivation in nix derivation show output, got %d", len(derivations))
	}
	for drvKey, rawDrv := range derivations {
		drvPath := drvKey
		if !strings.HasPrefix(drvPath, "/nix/store/") {
			drvPath = "/nix/store/" + drvPath
		}
		var drv struct {
			Outputs map[string]struct {
				Hash string `json:"hash"`
			} `json:"outputs"`
		}
		if err := json.Unmarshal(rawDrv, &drv); err != nil {
			return "", "", false, fmt.Errorf("parse derivation outputs for %s: %w", drvPath, err)
		}
		if len(drv.Outputs) != 1 {
			return drvPath, "", false, nil
		}
		for _, out := range drv.Outputs {
			if out.Hash == "" {
				return drvPath, "", false, nil
			}
			return drvPath, out.Hash, true, nil
		}
	}
	return "", "", false, nil
}

// ExtractMismatchHash extracts the `got:` hash for drvPath, ignoring mismatches from other derivations.
func ExtractMismatchHash(stderr, drvPath string) (string, bool) {
	targetName := derivationName(drvPath)
	cleaned := ansiEscapeRe.ReplaceAllString(stderr, "")
	sections := strings.Split(cleaned, mismatchPrefix)
	for _, section := range sections[1:] {
		foundPath, block, ok := strings.Cut(section, "'")
		if !ok {
			continue
		}
		matchesDrv := foundPath == drvPath ||
			(targetName != "" && derivationName(foundPath) == targetName && isZeroHash(fieldValue(block, "specified:")))
		if !matchesDrv {
			continue
		}
		if got := fieldValue(block, "got:"); got != "" {
			return got, true
		}
	}
	return "", false
}

func isZeroHash(raw string) bool {
	if raw == "" {
		return false
	}
	if sri, err := pin.ParseSriHash(raw); err == nil {
		return sri == pin.ZeroSriHash
	}
	hexPart := strings.TrimPrefix(raw, "sha256:")
	if sri, err := pin.SriFromHex(hexPart); err == nil {
		return sri == pin.ZeroSriHash
	}
	return false
}

func fieldValue(block, key string) string {
	for _, line := range strings.Split(block, "\n") {
		if rest, ok := strings.CutPrefix(strings.TrimSpace(line), key); ok {
			return strings.TrimSpace(rest)
		}
	}
	return ""
}

func derivationName(p string) string {
	_, name, ok := strings.Cut(path.Base(p), "-")
	if !ok {
		return ""
	}
	return name
}

func tailLines(raw []byte) string {
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	if len(lines) > errorTailLines {
		lines = lines[len(lines)-errorTailLines:]
	}
	return strings.Join(lines, "\n")
}
