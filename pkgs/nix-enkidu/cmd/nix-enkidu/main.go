package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/catalog"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

const staleExitCode = 3

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(args []string, stdout, stderr io.Writer) int {
	fs := flag.NewFlagSet("nix-enkidu", flag.ContinueOnError)
	fs.SetOutput(stderr)
	manifest := fs.String("manifest", "", "path to enkidu.toml (auto-discovered by default)")
	pins := fs.String("pins", "", "path to _src.json (defaults to _src.json next to manifest)")
	var opts catalog.Context
	fs.BoolVar(&opts.Update, "update", false, "write updated pins and, when no packages are specified, remove pins absent from the manifest")
	fs.BoolVar(&opts.Force, "force", false, "recompute unchanged pins (requires --update)")
	fs.StringVar(&opts.EvalExpr, "eval-expr", "", "Nix expression returning the package set for non-flake repos (requires --update)")
	fs.Usage = func() {
		fmt.Fprintln(stderr, "Usage: nix-enkidu [flags] [pkg...]")
		fmt.Fprintln(stderr, "\nCheck tracked packages (exit 3 when stale) or write pins with --update.")
		fs.PrintDefaults()
	}
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		return 2
	}

	if !opts.Update && (opts.Force || opts.EvalExpr != "") {
		fmt.Fprintln(stderr, "nix-enkidu: --force and --eval-expr require --update")
		return 2
	}

	ctx, err := loadContext(*manifest, *pins)
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}
	opts.Root = ctx.root
	report, err := catalog.Run(ctx.registry, opts, ctx.pinFile, ctx.pinsPath, fs.Args(), stderr)
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}
	if len(report.Changes) > 0 {
		fmt.Fprintln(stdout, catalog.FormatChanges(report.Changes))
	}
	for _, errLine := range report.Errors {
		fmt.Fprintf(stderr, "error: %s\n", errLine)
	}
	if len(report.Errors) > 0 {
		return 1
	}
	if len(report.Changes) == 0 {
		fmt.Fprintln(stdout, "Up to date")
		return 0
	}
	if !opts.Update {
		return staleExitCode
	}
	return 0
}

type runContext struct {
	root     string
	pinsPath string
	registry *catalog.Registry
	pinFile  *pin.File
}

func loadContext(manifest, pinsPath string) (*runContext, error) {
	cwd, err := os.Getwd()
	if err != nil {
		return nil, fmt.Errorf("get working directory: %w", err)
	}
	root, manifestPath, err := resolveManifest(cwd, manifest)
	if err != nil {
		return nil, err
	}
	if pinsPath == "" {
		pinsPath = filepath.Join(filepath.Dir(manifestPath), pin.DefaultFileName)
	} else if !filepath.IsAbs(pinsPath) {
		pinsPath = filepath.Join(cwd, pinsPath)
	}
	reg, err := catalog.LoadRegistry(manifestPath)
	if err != nil {
		return nil, err
	}
	pinFile, err := pin.LoadFile(pinsPath)
	if err != nil {
		return nil, err
	}
	return &runContext{
		root:     root,
		pinsPath: pinsPath,
		registry: reg,
		pinFile:  pinFile,
	}, nil
}

func resolveManifest(cwd, explicit string) (string, string, error) {
	if explicit != "" {
		if !filepath.IsAbs(explicit) {
			explicit = filepath.Join(cwd, explicit)
		}
		return findRepoRoot(filepath.Dir(explicit)), explicit, nil
	}
	root := findRepoRoot(cwd)
	candidates := []string{
		filepath.Join(cwd, catalog.DefaultManifestName),
		filepath.Join(root, catalog.DefaultManifestName),
		filepath.Join(root, "pkgs", catalog.DefaultManifestName),
	}
	for _, p := range candidates {
		if pathExists(p) {
			return root, p, nil
		}
	}
	return "", "", fmt.Errorf("failed to locate %s (checked %s, %s, %s)", catalog.DefaultManifestName, candidates[0], candidates[1], candidates[2])
}

func findRepoRoot(start string) string {
	dir := filepath.Clean(start)
	for {
		if pathExists(filepath.Join(dir, ".git")) || pathExists(filepath.Join(dir, ".jj")) || pathExists(filepath.Join(dir, "flake.nix")) {
			return dir
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return filepath.Clean(start)
		}
		dir = parent
	}
}

func pathExists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}
