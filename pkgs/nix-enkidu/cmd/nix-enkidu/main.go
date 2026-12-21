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
	fs.Usage = func() {
		fmt.Fprintln(stderr, "Usage: nix-enkidu check [pkg...]")
		fmt.Fprintln(stderr, "\nCheck whether tracked packages are up to date (exits 3 when stale).")
	}
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		return 2
	}

	root, pinFile, err := loadContext()
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}

	report, err := catalog.RunCheck(catalog.DefaultRegistry(), root, pinFile, fs.Args(), stderr)
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}
	printChanges(stdout, report.Changes, len(report.Errors) == 0)
	for _, errLine := range report.Errors {
		fmt.Fprintf(stderr, "error: %s\n", errLine)
	}
	if len(report.Errors) > 0 {
		return 1
	}
	if report.HasStale {
		return staleExitCode
	}
	return 0
}

func runUpdate(args []string, stdout, stderr io.Writer) int {
	fs := flag.NewFlagSet("update", flag.ContinueOnError)
	fs.SetOutput(stderr)
	force := fs.Bool("force", false, "recompute pins even when upstream version is unchanged")
	commit := fs.Bool("commit", false, "commit updated pin files with git")
	fs.Usage = func() {
		fmt.Fprintln(stderr, "Usage: nix-enkidu update [--force] [--commit] [pkg...]")
		fmt.Fprintln(stderr, "\nUpdate tracked package pins in pkgs/_src.json.")
		fs.PrintDefaults()
	}
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		return 2
	}

	root, pinFile, err := loadContext()
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}

	report, err := catalog.RunUpdate(catalog.DefaultRegistry(), root, pinFile, *force, fs.Args(), stderr)
	if err != nil {
		fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
		return 1
	}
	printChanges(stdout, report.Changes, len(report.Errors) == 0)
	if *commit {
		if err := catalog.CommitChanges(root, report); err != nil {
			fmt.Fprintf(stderr, "nix-enkidu: %v\n", err)
			return 1
		}
	}
	for _, errLine := range report.Errors {
		fmt.Fprintf(stderr, "error: %s\n", errLine)
	}
	if len(report.Errors) > 0 {
		return 1
	}
	return 0
}

func printChanges(w io.Writer, changes []catalog.Change, showUpToDate bool) {
	if len(changes) == 0 {
		if showUpToDate {
			fmt.Fprintln(w, "Up to date")
		}
		return
	}
	fmt.Fprintln(w, catalog.FormatChanges(changes))
}

func loadContext() (string, *pin.File, error) {
	cwd, err := os.Getwd()
	if err != nil {
		return "", nil, fmt.Errorf("get working directory: %w", err)
	}
	root, err := findRepoRoot(cwd)
	if err != nil {
		return "", nil, err
	}
	pinFile, err := pin.LoadFile(filepath.Join(root, pin.RelativePath))
	if err != nil {
		return "", nil, err
	}
	return root, pinFile, nil
}

func findRepoRoot(start string) (string, error) {
	dir := filepath.Clean(start)
	for {
		if pathExists(filepath.Join(dir, ".git")) || pathExists(filepath.Join(dir, ".jj")) {
			return dir, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", fmt.Errorf("failed to locate repository root above %s", start)
		}
		dir = parent
	}
}

func pathExists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

func printUsage(w io.Writer) {
	fmt.Fprintln(w, `nix-enkidu maintains package pins in pkgs/_src.json.

Usage:
  nix-enkidu check [pkg...]
  nix-enkidu update [--force] [--commit] [pkg...]`)
}
