package nixcmd

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"strings"

	enkidu "github.com/diffumist/nixos-config/pkgs/nix-enkidu"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

const (
	evalInputEnv   = "NIX_ENKIDU_INPUT"
	mismatchPrefix = "hash mismatch in fixed-output derivation '"
	errorTailLines = 20
)

var ansiEscapeRe = regexp.MustCompile(`\x1b\[[0-9;]*[a-zA-Z]`)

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

// VerifyPackagesDrvPaths evaluates every candidate pin in a single `nix eval` call,
// returning per-package errors only for candidates that fail evaluation.
func VerifyPackagesDrvPaths(root, evalExpr string, candidates map[string]pin.Pin) (map[string]error, error) {
	if len(candidates) == 0 {
		return nil, nil
	}
	body := `
pkgs.lib.mapAttrs (name: rawPin:
  let
    pin = enkidu.mkPin pkgs rawPin;
  in
  (builtins.tryEval ((getPkg name).override { inherit pin; }).drvPath).success
) args
`
	var results map[string]bool
	if err := evalNix(root, evalExpr, candidates, body, &results); err != nil {
		return nil, fmt.Errorf("batch evaluate drvPaths: %w", err)
	}
	errs := make(map[string]error)
	for name, ok := range results {
		if !ok {
			errs[name] = evalSingleDrvError(root, evalExpr, name, candidates[name])
		}
	}
	return errs, nil
}

func evalSingleDrvError(root, evalExpr, pkgName string, candidate pin.Pin) error {
	args := struct {
		Pkg string  `json:"pkg"`
		Pin pin.Pin `json:"pin"`
	}{
		Pkg: pkgName,
		Pin: candidate,
	}
	body := `
let
  pin = enkidu.mkPin pkgs args.pin;
in
((getPkg args.pkg).override { inherit pin; }).drvPath
`
	var drvPath string
	if err := evalNix(root, evalExpr, args, body, &drvPath); err != nil {
		return fmt.Errorf("evaluate %s.drvPath: %w", pkgName, err)
	}
	return fmt.Errorf("evaluate %s.drvPath failed", pkgName)
}

func ComputeFODHash(root, evalExpr, pkgName, hashName, subpath string, candidate pin.Pin) (string, error) {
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
  pin = enkidu.mkPin pkgs args.pin;
  pkg = (getPkg args.pkg).override { inherit pin; };
in
pkgs.lib.getAttrFromPath (pkgs.lib.splitString "." args.subpath) pkg
`
	inputJSON, expr, err := buildNixExpr(root, evalExpr, args, body)
	if err != nil {
		return "", err
	}

	buildCmd := exec.Command("nix", "build", "--no-link", "--log-format", "raw", "--impure", "--expr", expr)
	buildCmd.Dir = root
	buildCmd.Env = append(os.Environ(), evalInputEnv+"="+inputJSON)
	var buildErr bytes.Buffer
	buildCmd.Stderr = &buildErr
	if err := buildCmd.Run(); err == nil {
		return "", fmt.Errorf("%s.%s unexpectedly built with fake zero hash", pkgName, subpath)
	}
	got, ok := ExtractMismatchHash(buildErr.String())
	if !ok {
		return "", fmt.Errorf("no zero-hash mismatch for %s.%s in nix build output:\n%s", pkgName, subpath, tailLines(buildErr.Bytes()))
	}
	return pin.ParseSriHash(got)
}

func buildNixExpr(root, evalExpr string, args any, body string) (string, string, error) {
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

	var preamble string
	if strings.TrimSpace(evalExpr) != "" {
		preamble = fmt.Sprintf(`  pkgSet = (%s);
  pkgs = if pkgSet ? fetchFromGitHub then pkgSet else import <nixpkgs> { system = builtins.currentSystem; };
  getPkg = name:
    if pkgSet ? ${name} then pkgSet.${name}
    else throw "package ${name} not found in --eval-expr output";`, evalExpr)
	} else {
		preamble = `  flake = builtins.getFlake input.root;
  system = builtins.currentSystem;
  legacy = flake.legacyPackages.${system} or { };
  packages = flake.packages.${system} or { };
  pkgs =
    if legacy ? fetchFromGitHub then legacy
    else if flake ? inputs && flake.inputs ? nixpkgs then flake.inputs.nixpkgs.legacyPackages.${system}
    else import <nixpkgs> { inherit system; };
  getPkg = name:
    if packages ? ${name} then packages.${name}
    else if legacy ? ${name} then legacy.${name}
    else throw "package ${name} not found in flake.packages.${system} or flake.legacyPackages.${system}";`
	}

	expr := fmt.Sprintf(`let
  input = builtins.fromJSON (builtins.getEnv %q);
%s
  enkidu = (
%s
  ) { inherit (pkgs) lib; };
  args = input.args;
in
%s`, evalInputEnv, preamble, enkidu.LibNix, body)
	return string(encoded), expr, nil
}

func evalNix(root, evalExpr string, args any, body string, out any) error {
	inputJSON, expr, err := buildNixExpr(root, evalExpr, args, body)
	if err != nil {
		return err
	}

	cmd := exec.Command("nix", "eval", "--json", "--impure", "--expr", expr)
	cmd.Dir = root
	cmd.Env = append(os.Environ(), evalInputEnv+"="+inputJSON)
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

// ExtractMismatchHash extracts the `got:` hash for the probed FOD whose `specified:` hash is zero.
func ExtractMismatchHash(stderr string) (string, bool) {
	cleaned := ansiEscapeRe.ReplaceAllString(stderr, "")
	sections := strings.Split(cleaned, mismatchPrefix)
	for _, section := range sections[1:] {
		_, block, ok := strings.Cut(section, "'")
		if !ok {
			continue
		}
		if !isZeroHash(fieldValue(block, "specified:")) {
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

func tailLines(raw []byte) string {
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	if len(lines) > errorTailLines {
		lines = lines[len(lines)-errorTailLines:]
	}
	return strings.Join(lines, "\n")
}
