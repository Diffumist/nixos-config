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

type commonFlags struct {
	manifest string
	pins     string
}

func bindCommonFlags(fs *flag.FlagSet, opts *commonFlags) {
	fs.StringVar(&opts.manifest, "manifest", "", "path to enkidu.toml (auto-discovered by default)")
	fs.StringVar(&opts.pins, "pins", "", "path to _src.json (defaults to _src.json next to manifest)")
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(args []string, stdout, stderr io.Writer) int {
	if len(args) == 0 {
		printUsage(stderr)
		return 2
	}

	switch args[0] {
	case "-h", "--help", "help":
		printUsage(stdout)
		return 0
	case "check":
		return runCheck(args[1:], stdout, stderr)
	case "update":
		return runUpdate(args[1:], stdout, stderr)
	default:
		fmt.Fprintf(stderr, "nix-enkidu: unknown subcommand %q\n\n", args[0])
		printUsage(stderr)
		return 2
	}
}

func runCheck(args []string, stdout, stderr io.Writer) int {
	fs := flag.NewFlagSet("check", flag.ContinueOnError)
	fs.SetOutput(stderr)
	var opts commonFlags
	bindCommonFlags(fs, &opts)
	fs.Usage = func() {
		fmt.Fprintln(stderr, "Usage: nix-enkidu check [flags] [pkg...]")
		fmt.Fprintln(stderr, "\nCheck whether tracked packages are up to date (exits 3 when stale).")
		fs.PrintDefaults()
	}
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		return 2
	}

	ctx, err := loadContext(opts)
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}

	report, err := catalog.RunCheck(ctx.registry, ctx.pinFile, fs.Args(), stderr)
	return printReport(stdout, stderr, report, err, staleExitCode)
}

func runUpdate(args []string, stdout, stderr io.Writer) int {
	fs := flag.NewFlagSet("update", flag.ContinueOnError)
	fs.SetOutput(stderr)
	var opts commonFlags
	bindCommonFlags(fs, &opts)
	evalExpr := fs.String("eval-expr", "", "custom Nix expression returning the package set (for non-flake repos)")
	force := fs.Bool("force", false, "recompute pins even when upstream version is unchanged")
	fs.Usage = func() {
		fmt.Fprintln(stderr, "Usage: nix-enkidu update [flags] [pkg...]")
		fmt.Fprintln(stderr, "\nUpdate tracked package pins.")
		fs.PrintDefaults()
	}
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		return 2
	}

	ctx, err := loadContext(opts)
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}

	report, err := catalog.RunUpdate(ctx.registry, ctx.root, ctx.pinsPath, *evalExpr, ctx.pinFile, *force, fs.Args(), stderr)
	return printReport(stdout, stderr, report, err, 0)
}

func printReport(stdout, stderr io.Writer, report catalog.Report, err error, changesExitCode int) int {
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
	return changesExitCode
}

type runContext struct {
	root     string
	pinsPath string
	registry *catalog.Registry
	pinFile  *pin.File
}

func loadContext(opts commonFlags) (*runContext, error) {
	cwd, err := os.Getwd()
	if err != nil {
		return nil, fmt.Errorf("get working directory: %w", err)
	}
	root, manifestPath, err := resolveManifest(cwd, opts.manifest)
	if err != nil {
		return nil, err
	}
	pinsPath := opts.pins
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

func printUsage(w io.Writer) {
	fmt.Fprintln(w, `nix-enkidu maintains declarative package pins.

Usage:
  nix-enkidu check [--manifest PATH] [--pins PATH] [pkg...]
  nix-enkidu update [--manifest PATH] [--pins PATH] [--eval-expr EXPR] [--force] [pkg...]`)
}
