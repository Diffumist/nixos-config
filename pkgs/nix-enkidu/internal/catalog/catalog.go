package catalog

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/curl"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/githttp"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/github"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/nixcmd"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/progress"
)

const (
	workerConcurrency     = 16
	nixConcurrency        = 2
	shortCommitLength     = 7
	cloudflareIPsRelPath  = "pkgs/cloudflare-ip-ranges/ips.json"
	cloudflareIPsEndpoint = "https://api.cloudflare.com/client/v4/ips"
)

type Mode int

const (
	ModeCheck Mode = iota
	ModeUpdate
)

type OutcomeKind int

const (
	OutcomeUpToDate OutcomeKind = iota
	OutcomeStale
	OutcomeUpdatePin
	OutcomeWriteFile
)

type Outcome struct {
	Kind         OutcomeKind
	Version      string
	Current      string
	Latest       string
	NoteURL      string
	Pin          pin.Pin
	RelativePath string
	Content      []byte
	Change       Change
}

type Change struct {
	Name    string
	Line    string
	NoteURL string
}

type FODSpec struct {
	HashName string
	Subpath  string
}

type Handler func(ctx *Context) (Outcome, error)

type Entry struct {
	Name    string
	InPins  bool
	Handler Handler
}

type Registry struct {
	order   []string
	entries map[string]Entry
}

func DefaultRegistry() *Registry {
	r := &Registry{entries: make(map[string]Entry)}

	// Custom updaters
	r.register("cloudflare-ip-ranges", false, updateCloudflareIPRanges)
	r.register("monitor-hub", true, updateMonitorHub)
	r.register("repicturer", true, updateRepicturer)
	r.register("wayland-mcp", true, updateWaylandMCP)

	// GitHub binary releases (single-arch)
	r.register("apple-emoji-font", true, githubBinaryRelease("samuelngs", "apple-emoji-ttf", "", false, func(string) string {
		return "ttf-apple-emoji.pkg.tar.zst"
	}))
	r.register("monworker", true, githubBinaryRelease("monbooru", "monworker", "v", false, func(v string) string {
		return fmt.Sprintf("monworker_%s_linux_amd64.tar.gz", v)
	}))
	r.register("mygo-music", true, githubBinaryRelease("egoist", "mygo-music", "v", false, func(v string) string {
		return fmt.Sprintf("mygo-music-%s-linux-amd64.tar.gz", v)
	}))
	r.register("sshyard", true, githubBinaryRelease("Licoy", "sshyard", "v", false, func(v string) string {
		return fmt.Sprintf("sshyard-%s-linux-amd64.tar.gz", v)
	}))
	r.register("winc", true, githubBinaryRelease("DEEIX-AI", "Winc", "v", false, func(v string) string {
		return fmt.Sprintf("winc-%s-1-x86_64.pkg.tar.zst", v)
	}))

	// GitHub binary releases (multi-arch: x86_64-linux + aarch64-linux)
	r.register("concord", true, githubMultiArchRelease("concord-net", "concord", "v", false, func(v string) map[string]string {
		dotted := strings.ReplaceAll(v, "+", ".")
		return map[string]string{
			"x86_64-linux":  fmt.Sprintf("concord-v%s-x86_64-unknown-linux-gnu.tar.gz", dotted),
			"aarch64-linux": fmt.Sprintf("concord-v%s-aarch64-unknown-linux-gnu.tar.gz", dotted),
		}
	}))
	r.register("komari-monitor", true, githubMultiArchRelease("komari-monitor", "komari", "", true, func(string) map[string]string {
		return map[string]string{
			"x86_64-linux":  "komari-linux-amd64",
			"aarch64-linux": "komari-linux-arm64",
		}
	}))
	r.register("magpie", true, githubMultiArchRelease("yetone", "magpie-releases", "v", false, func(string) map[string]string {
		return map[string]string{
			"x86_64-linux":  "magpie-linux-amd64",
			"aarch64-linux": "magpie-linux-arm64",
		}
	}))
	r.register("mayoi", true, githubMultiArchRelease("sorrycc", "Mayoi", "v", false, func(v string) map[string]string {
		return map[string]string{
			"x86_64-linux":  fmt.Sprintf("mayoi-%s-linux-amd64.tar.gz", v),
			"aarch64-linux": fmt.Sprintf("mayoi-%s-linux-arm64.tar.gz", v),
		}
	}))
	r.register("pail", true, githubMultiArchRelease("DejavuMoe", "Pail", "v", false, func(v string) map[string]string {
		return map[string]string{
			"x86_64-linux":  fmt.Sprintf("Pail-v%s-linux-amd64.tar.gz", v),
			"aarch64-linux": fmt.Sprintf("Pail-v%s-linux-arm64.tar.gz", v),
		}
	}))

	// GitHub release source builds
	r.register("alint", true, githubReleaseSource("alint-dev", "alint", "v", false, []FODSpec{
		{HashName: "pnpmDeps", Subpath: "pnpmDeps"},
	}))
	r.register("cargo-ftp", true, githubReleaseSource("hyprlab", "cargo", "v", false, []FODSpec{
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}))
	r.register("crychic", true, githubReleaseSource("crychic-dev", "crychic", "v", true, []FODSpec{
		{HashName: "vendorHash", Subpath: "goModules"},
	}))
	r.register("grok2api", true, githubReleaseSource("chenyme", "grok2api", "v", false, []FODSpec{
		{HashName: "pnpmDeps", Subpath: "pnpmDeps"},
		{HashName: "vendorHash", Subpath: "goModules"},
	}))
	r.register("kikoto", true, githubReleaseSource("yexca", "kikoto", "v", false, []FODSpec{
		{HashName: "npmDeps", Subpath: "npmDeps"},
		{HashName: "vendorHash", Subpath: "goModules"},
	}))
	r.register("monbooru", true, githubReleaseSource("monbooru", "monbooru", "v", false, []FODSpec{
		{HashName: "vendorHash", Subpath: "goModules"},
	}))
	r.register("monitor-agent", true, githubReleaseSource("monitor-probe", "agent", "v", false, []FODSpec{
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}))
	r.register("ssh-mcp", true, githubReleaseSource("taigrr", "ssh-mcp", "v", false, []FODSpec{
		{HashName: "vendorHash", Subpath: "goModules"},
	}))
	r.register("tailremote", true, githubReleaseSource("LewisOrton", "tailremote", "v", false, nil))
	r.register("termgram", true, githubReleaseSource("iebb", "termgram", "v", false, []FODSpec{
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}))
	r.register("weavon", true, githubReleaseSource("weavon", "weavon", "v", false, []FODSpec{
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}))
	r.register("xsz", true, githubReleaseSource("SaltyKitkat", "xsz", "v", false, nil))

	// GitHub tag-only source builds (no GitHub Release objects)
	r.register("ranet", true, githubTagSource("NickCao", "ranet", "v", []FODSpec{
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}))
	r.register("tel42verifier", true, githubTagSource("strexp", "tel42verifier", "v", []FODSpec{
		{HashName: "vendorHash", Subpath: "goModules"},
	}))

	slices.Sort(r.order)
	return r
}

func (r *Registry) register(name string, inPins bool, handler Handler) {
	if _, exists := r.entries[name]; exists {
		panic("duplicate package registered: " + name)
	}
	r.entries[name] = Entry{Name: name, InPins: inPins, Handler: handler}
	r.order = append(r.order, name)
}

func (r *Registry) Names() []string {
	return slices.Clone(r.order)
}

func (r *Registry) PinnedNames() []string {
	var names []string
	for _, name := range r.order {
		if r.entries[name].InPins {
			names = append(names, name)
		}
	}
	return names
}

type RunResult struct {
	Name    string
	Outcome Outcome
	Err     error
}

type CheckReport struct {
	Changes  []Change
	HasStale bool
	Errors   []string
}

type UpdateReport struct {
	UpdatedPackages []string
	Changes         []Change
	ModifiedFiles   []string
	Errors          []string
}

type Context struct {
	Name     string
	Root     string
	Current  *pin.Pin
	Force    bool
	Mode     Mode
	nixSem   chan struct{}
	progress *progress.Tracker
}

func (c *Context) setStage(stage string) {
	c.progress.Stage(c.Name, stage)
}

func (c *Context) withNix(fn func() error) error {
	c.nixSem <- struct{}{}
	defer func() { <-c.nixSem }()
	return fn()
}

func (c *Context) checkVersion(latest, noteURL string) (Outcome, bool) {
	current := ""
	if c.Current != nil {
		current = c.Current.Version
	}
	if !c.Force && current == latest {
		return Outcome{Kind: OutcomeUpToDate, Version: latest}, true
	}
	if c.Mode == ModeCheck {
		return Outcome{Kind: OutcomeStale, Current: current, Latest: latest, NoteURL: noteURL}, true
	}
	return Outcome{}, false
}

func (c *Context) checkCommit(latestCommit, noteURL string) (Outcome, bool) {
	currentCommit := ""
	if c.Current != nil {
		currentCommit = c.Current.Commit()
	}
	if !c.Force && currentCommit == latestCommit {
		version := shortCommit(latestCommit)
		if c.Current != nil && c.Current.Version != "" {
			version = c.Current.Version
		}
		return Outcome{Kind: OutcomeUpToDate, Version: version}, true
	}
	if c.Mode == ModeCheck {
		return Outcome{
			Kind:    OutcomeStale,
			Current: shortCommit(currentCommit),
			Latest:  shortCommit(latestCommit),
			NoteURL: noteURL,
		}, true
	}
	return Outcome{}, false
}

func (c *Context) prefetchAsset(asset github.Asset) (string, error) {
	if sri, ok, err := asset.DigestSri(); err != nil {
		return "", err
	} else if ok {
		return sri, nil
	}
	c.setStage("prefetch")
	var hash string
	err := c.withNix(func() error {
		var err error
		hash, err = nixcmd.PrefetchURL(asset.URL)
		return err
	})
	return hash, err
}

func (c *Context) prefetchGitHubTag(owner, repo, tag string) (string, error) {
	c.setStage("prefetch")
	var hash string
	err := c.withNix(func() error {
		var err error
		hash, err = nixcmd.PrefetchGitHubTag(owner, repo, tag)
		return err
	})
	return hash, err
}

func (c *Context) prefetchGiteaRev(domain, owner, repo, rev string) (string, error) {
	c.setStage("prefetch")
	var hash string
	err := c.withNix(func() error {
		var err error
		hash, err = nixcmd.PrefetchGiteaRev(domain, owner, repo, rev)
		return err
	})
	return hash, err
}

func (c *Context) resolveFODs(candidate *pin.Pin, specs []FODSpec) error {
	if len(specs) == 0 {
		return nil
	}
	if candidate.Hashes == nil {
		candidate.Hashes = make(map[string]string, len(specs))
	}
	// Seed unknown hash keys with zero so nix eval succeeds while probing earlier FODs.
	for _, spec := range specs {
		if candidate.Hashes[spec.HashName] == "" {
			candidate.Hashes[spec.HashName] = pin.ZeroSriHash
		}
	}
	for _, spec := range specs {
		c.setStage("FOD " + spec.HashName)
		var resolved string
		err := c.withNix(func() error {
			var err error
			resolved, err = nixcmd.ComputeFODHash(c.Root, c.Name, spec.HashName, spec.Subpath, *candidate)
			return err
		})
		if err != nil {
			return err
		}
		candidate.Hashes[spec.HashName] = resolved
	}
	return nil
}

func (c *Context) verifyDrv(candidate pin.Pin) error {
	c.setStage("verify")
	return c.withNix(func() error {
		_, err := nixcmd.EvalPackageDrvPath(c.Root, c.Name, candidate)
		return err
	})
}

func (c *Context) updatePinOutcome(candidate pin.Pin, noteURL string) Outcome {
	return Outcome{
		Kind: OutcomeUpdatePin,
		Pin:  candidate,
		Change: Change{
			Name:    c.Name,
			Line:    FormatVersionChange(c.Name, pinVersionLabel(c.Current), pinVersionLabel(&candidate)),
			NoteURL: noteURL,
		},
	}
}

func RunCheck(r *Registry, root string, pinFile *pin.File, targets []string, progressOut io.Writer) (CheckReport, error) {
	results, err := execute(r, root, pinFile, false, ModeCheck, targets, progressOut)
	if err != nil {
		return CheckReport{}, err
	}
	var report CheckReport
	for _, res := range results {
		if res.Err != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, res.Err))
			continue
		}
		if res.Outcome.Kind == OutcomeStale {
			report.HasStale = true
			report.Changes = append(report.Changes, Change{
				Name:    res.Name,
				Line:    FormatVersionChange(res.Name, res.Outcome.Current, res.Outcome.Latest),
				NoteURL: res.Outcome.NoteURL,
			})
		}
	}
	return report, nil
}

func RunUpdate(r *Registry, root string, pinFile *pin.File, force bool, targets []string, progressOut io.Writer) (UpdateReport, error) {
	results, err := execute(r, root, pinFile, force, ModeUpdate, targets, progressOut)
	if err != nil {
		return UpdateReport{}, err
	}

	var report UpdateReport
	pinsDirty := false
	type fileWrite struct {
		name    string
		relPath string
		content []byte
		change  Change
	}
	var extraWrites []fileWrite

	for _, res := range results {
		if res.Err != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, res.Err))
			continue
		}
		switch res.Outcome.Kind {
		case OutcomeUpdatePin:
			existing, exists := pinFile.Packages[res.Name]
			if !exists || !existing.Equal(res.Outcome.Pin) {
				pinFile.Packages[res.Name] = res.Outcome.Pin
				pinsDirty = true
				report.UpdatedPackages = append(report.UpdatedPackages, res.Name)
				report.Changes = append(report.Changes, res.Outcome.Change)
			}
		case OutcomeWriteFile:
			extraWrites = append(extraWrites, fileWrite{
				name:    res.Name,
				relPath: res.Outcome.RelativePath,
				content: res.Outcome.Content,
				change:  res.Outcome.Change,
			})
		}
	}

	if pinsDirty {
		encoded, err := pin.MarshalPretty(pinFile)
		if err != nil {
			return report, fmt.Errorf("marshal %s: %w", pin.RelativePath, err)
		}
		changed, err := pin.WriteAtomic(filepath.Join(root, pin.RelativePath), encoded)
		if err != nil {
			return report, err
		}
		if changed {
			report.ModifiedFiles = append(report.ModifiedFiles, pin.RelativePath)
		}
	}

	for _, w := range extraWrites {
		changed, err := pin.WriteAtomic(filepath.Join(root, w.relPath), w.content)
		if err != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", w.name, err))
			continue
		}
		if changed {
			report.ModifiedFiles = append(report.ModifiedFiles, w.relPath)
			report.UpdatedPackages = append(report.UpdatedPackages, w.name)
			report.Changes = append(report.Changes, w.change)
		}
	}

	return report, nil
}

func FormatChanges(changes []Change) string {
	var b strings.Builder
	b.WriteString("Changes:")
	var notes []Change
	for _, ch := range changes {
		b.WriteByte('\n')
		b.WriteString(ch.Line)
		if ch.NoteURL != "" {
			notes = append(notes, ch)
		}
	}
	if len(notes) > 0 {
		b.WriteString("\n\nRelease notes:")
		for _, ch := range notes {
			b.WriteByte('\n')
			b.WriteString(ch.Name)
			b.WriteString(": ")
			b.WriteString(ch.NoteURL)
		}
	}
	return b.String()
}

func CommitChanges(root string, report UpdateReport) error {
	if len(report.ModifiedFiles) == 0 {
		return nil
	}
	var args []string
	if len(report.Changes) == 1 {
		ch := report.Changes[0]
		args = []string{"commit", "--only", "-m", ch.Line}
		if ch.NoteURL != "" {
			args = append(args, "-m", "Release notes: "+ch.NoteURL)
		}
	} else {
		subject := fmt.Sprintf("pkgs: update %d packages", len(report.UpdatedPackages))
		args = []string{"commit", "--only", "-m", subject, "-m", FormatChanges(report.Changes)}
	}
	args = append(args, "--")
	args = append(args, report.ModifiedFiles...)

	cmd := exec.Command("git", args...)
	cmd.Dir = root
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("git commit failed (%w): %s", err, strings.TrimSpace(stderr.String()))
	}
	return nil
}

func execute(r *Registry, root string, pinFile *pin.File, force bool, mode Mode, targets []string, progressOut io.Writer) ([]RunResult, error) {
	selected, err := selectEntries(r, targets)
	if err != nil {
		return nil, err
	}

	label := "check"
	if mode == ModeUpdate {
		label = "update"
	}
	var tracker *progress.Tracker
	if progressOut != nil {
		tracker = progress.New(progressOut, label, len(selected))
		defer tracker.Finish()
	}

	results := make([]RunResult, len(selected))
	workerSem := make(chan struct{}, workerConcurrency)
	nixSem := make(chan struct{}, nixConcurrency)

	var wg sync.WaitGroup
	for i, entry := range selected {
		wg.Add(1)
		go func(idx int, e Entry) {
			defer wg.Done()
			workerSem <- struct{}{}
			defer func() { <-workerSem }()

			tracker.Start(e.Name, "")

			var current *pin.Pin
			if existing, ok := pinFile.Packages[e.Name]; ok {
				copied := existing.Clone()
				current = &copied
			}
			ctx := &Context{
				Name:     e.Name,
				Root:     root,
				Current:  current,
				Force:    force,
				Mode:     mode,
				nixSem:   nixSem,
				progress: tracker,
			}
			outcome, err := e.Handler(ctx)
			results[idx] = RunResult{
				Name:    e.Name,
				Outcome: outcome,
				Err:     err,
			}
			tracker.Done(e.Name, nonTTYDetail(mode, current, outcome, err))
		}(i, entry)
	}
	wg.Wait()
	return results, nil
}

func nonTTYDetail(mode Mode, current *pin.Pin, outcome Outcome, err error) string {
	if mode != ModeUpdate {
		return ""
	}
	if err != nil {
		return "failed"
	}
	switch outcome.Kind {
	case OutcomeUpdatePin:
		if current != nil && current.Version != "" && current.Version != outcome.Pin.Version {
			return fmt.Sprintf("%s → %s", current.Version, outcome.Pin.Version)
		}
		return "updated " + outcome.Pin.Version
	case OutcomeWriteFile:
		return "updated"
	default:
		return ""
	}
}

func selectEntries(r *Registry, targets []string) ([]Entry, error) {
	if len(targets) == 0 {
		entries := make([]Entry, 0, len(r.order))
		for _, name := range r.order {
			entries = append(entries, r.entries[name])
		}
		return entries, nil
	}
	var unknown []string
	seen := make(map[string]struct{}, len(targets))
	entries := make([]Entry, 0, len(targets))
	for _, name := range targets {
		if _, dup := seen[name]; dup {
			continue
		}
		seen[name] = struct{}{}
		entry, ok := r.entries[name]
		if !ok {
			unknown = append(unknown, name)
			continue
		}
		entries = append(entries, entry)
	}
	if len(unknown) > 0 {
		return nil, fmt.Errorf("unknown package target(s): %s", strings.Join(unknown, ", "))
	}
	return entries, nil
}

// --- Updater builders ---

func fetchGitHubRelease(owner, repo string, includePrerelease bool) (github.Release, error) {
	if includePrerelease {
		return github.LatestAnyRelease(owner, repo)
	}
	return github.LatestRelease(owner, repo)
}

func extractVersion(release github.Release, tagPrefix string) (string, error) {
	if tagPrefix == "" {
		return release.Tag, nil
	}
	return release.StripTag(tagPrefix)
}

func githubBinaryRelease(owner, repo, tagPrefix string, includePrerelease bool, assetName func(version string) string) Handler {
	return func(ctx *Context) (Outcome, error) {
		release, err := fetchGitHubRelease(owner, repo, includePrerelease)
		if err != nil {
			return Outcome{}, err
		}
		version, err := extractVersion(release, tagPrefix)
		if err != nil {
			return Outcome{}, err
		}
		if out, done := ctx.checkVersion(version, release.HTMLURL); done {
			return out, nil
		}
		asset, err := release.ResolveAsset(assetName(version))
		if err != nil {
			return Outcome{}, err
		}
		hash, err := ctx.prefetchAsset(asset)
		if err != nil {
			return Outcome{}, err
		}
		candidate := pin.Pin{
			Version: version,
			Src: &pin.Source{
				Fetcher: "url",
				URL:     asset.URL,
				Hash:    hash,
			},
		}
		if err := ctx.verifyDrv(candidate); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
	}
}

func githubMultiArchRelease(owner, repo, tagPrefix string, includePrerelease bool, assetsByArch func(version string) map[string]string) Handler {
	return func(ctx *Context) (Outcome, error) {
		release, err := fetchGitHubRelease(owner, repo, includePrerelease)
		if err != nil {
			return Outcome{}, err
		}
		version, err := extractVersion(release, tagPrefix)
		if err != nil {
			return Outcome{}, err
		}
		if out, done := ctx.checkVersion(version, release.HTMLURL); done {
			return out, nil
		}
		wanted := assetsByArch(version)
		sources := make(map[string]pin.Source, len(wanted))
		for arch, name := range wanted {
			asset, err := release.ResolveAsset(name)
			if err != nil {
				return Outcome{}, err
			}
			hash, err := ctx.prefetchAsset(asset)
			if err != nil {
				return Outcome{}, err
			}
			sources[arch] = pin.Source{
				Fetcher: "url",
				URL:     asset.URL,
				Hash:    hash,
			}
		}
		candidate := pin.Pin{
			Version: version,
			Sources: sources,
		}
		if err := ctx.verifyDrv(candidate); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
	}
}

func githubReleaseSource(owner, repo, tagPrefix string, includePrerelease bool, fods []FODSpec) Handler {
	return func(ctx *Context) (Outcome, error) {
		release, err := fetchGitHubRelease(owner, repo, includePrerelease)
		if err != nil {
			return Outcome{}, err
		}
		version, err := extractVersion(release, tagPrefix)
		if err != nil {
			return Outcome{}, err
		}
		if out, done := ctx.checkVersion(version, release.HTMLURL); done {
			return out, nil
		}
		hash, err := ctx.prefetchGitHubTag(owner, repo, release.Tag)
		if err != nil {
			return Outcome{}, err
		}
		candidate := pin.Pin{
			Version: version,
			Src: &pin.Source{
				Fetcher: "github",
				Owner:   owner,
				Repo:    repo,
				Tag:     release.Tag,
				Hash:    hash,
			},
		}
		if err := ctx.resolveFODs(&candidate, fods); err != nil {
			return Outcome{}, err
		}
		if err := ctx.verifyDrv(candidate); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
	}
}

func githubTagSource(owner, repo, tagPrefix string, fods []FODSpec) Handler {
	return func(ctx *Context) (Outcome, error) {
		tag, version, err := github.LatestSemverTag(owner, repo, tagPrefix)
		if err != nil {
			return Outcome{}, err
		}
		tagURL := fmt.Sprintf("https://github.com/%s/%s/releases/tag/%s", owner, repo, tag)
		if out, done := ctx.checkVersion(version, tagURL); done {
			return out, nil
		}
		hash, err := ctx.prefetchGitHubTag(owner, repo, tag)
		if err != nil {
			return Outcome{}, err
		}
		candidate := pin.Pin{
			Version: version,
			Src: &pin.Source{
				Fetcher: "github",
				Owner:   owner,
				Repo:    repo,
				Tag:     tag,
				Hash:    hash,
			},
		}
		if err := ctx.resolveFODs(&candidate, fods); err != nil {
			return Outcome{}, err
		}
		if err := ctx.verifyDrv(candidate); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, tagURL), nil
	}
}

// --- Custom updaters ---

func updateMonitorHub(ctx *Context) (Outcome, error) {
	release, err := github.LatestRelease("monitor-probe", "monitor")
	if err != nil {
		return Outcome{}, err
	}
	version, err := release.StripTag("v")
	if err != nil {
		return Outcome{}, err
	}
	if out, done := ctx.checkVersion(version, release.HTMLURL); done {
		return out, nil
	}
	srcHash, err := ctx.prefetchGitHubTag("monitor-probe", "monitor", release.Tag)
	if err != nil {
		return Outcome{}, err
	}
	pinURL := fmt.Sprintf("https://raw.githubusercontent.com/monitor-probe/monitor/%s/web-theme.pin", release.Tag)
	rawThemePin, err := curl.Get(pinURL)
	if err != nil {
		return Outcome{}, fmt.Errorf("fetch web-theme.pin: %w", err)
	}
	themeVersion, themeSha256, err := ParseWebThemePin(string(rawThemePin))
	if err != nil {
		return Outcome{}, err
	}

	candidate := pin.Pin{
		Version: version,
		Src: &pin.Source{
			Fetcher: "github",
			Owner:   "monitor-probe",
			Repo:    "monitor",
			Tag:     release.Tag,
			Hash:    srcHash,
		},
		Extra: map[string]pin.Source{
			"defaultTheme": {
				Fetcher: "url",
				URL:     fmt.Sprintf("https://github.com/monitor-probe/monitor-theme-default/releases/download/%s/theme.tar.gz", themeVersion),
				Sha256:  themeSha256,
			},
		},
		Meta: map[string]string{
			"themeVersion": themeVersion,
			"themeSha256":  themeSha256,
		},
	}
	fods := []FODSpec{
		{HashName: "npmDeps", Subpath: "npmDeps"},
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}
	if err := ctx.resolveFODs(&candidate, fods); err != nil {
		return Outcome{}, err
	}
	if err := ctx.verifyDrv(candidate); err != nil {
		return Outcome{}, err
	}
	return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
}

func ParseWebThemePin(raw string) (string, string, error) {
	fields := strings.Fields(raw)
	if len(fields) < 2 {
		return "", "", fmt.Errorf("malformed web-theme.pin: %q", strings.TrimSpace(raw))
	}
	themeVersion, themeSha256 := fields[0], fields[1]
	if _, err := pin.SriFromHex(themeSha256); err != nil {
		return "", "", fmt.Errorf("invalid sha256 in web-theme.pin: %w", err)
	}
	return themeVersion, themeSha256, nil
}

func updateRepicturer(ctx *Context) (Outcome, error) {
	release, err := github.LatestRelease("Valdraath", "repicturer")
	if err != nil {
		return Outcome{}, err
	}
	version, err := release.StripTag("v")
	if err != nil {
		return Outcome{}, err
	}
	if out, done := ctx.checkVersion(version, release.HTMLURL); done {
		return out, nil
	}
	srcHash, err := ctx.prefetchGitHubTag("Valdraath", "repicturer", release.Tag)
	if err != nil {
		return Outcome{}, err
	}
	modelsAsset, err := release.ResolveAsset("RePicturer-linux.zip")
	if err != nil {
		return Outcome{}, err
	}
	modelsHash, err := ctx.prefetchAsset(modelsAsset)
	if err != nil {
		return Outcome{}, err
	}
	candidate := pin.Pin{
		Version: version,
		Src: &pin.Source{
			Fetcher: "github",
			Owner:   "Valdraath",
			Repo:    "repicturer",
			Tag:     release.Tag,
			Hash:    srcHash,
		},
		Extra: map[string]pin.Source{
			"models": {
				Fetcher: "url",
				URL:     modelsAsset.URL,
				Hash:    modelsHash,
			},
		},
	}
	if err := ctx.verifyDrv(candidate); err != nil {
		return Outcome{}, err
	}
	return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
}

func updateWaylandMCP(ctx *Context) (Outcome, error) {
	const (
		domain = "git.418.cat"
		owner  = "DiftFork"
		repo   = "wayland-mcp"
		branch = "fix/niri-virtual-keyboard-modifiers"
	)
	commit, err := githttp.ResolveRef(fmt.Sprintf("https://%s/%s/%s", domain, owner, repo), "refs/heads/"+branch)
	if err != nil {
		return Outcome{}, err
	}
	commitURL := fmt.Sprintf("https://%s/%s/%s/commit/%s", domain, owner, repo, commit)
	if out, done := ctx.checkCommit(commit, commitURL); done {
		return out, nil
	}
	dateStr, err := fetchGiteaCommitDate(domain, owner, repo, commit)
	if err != nil {
		return Outcome{}, err
	}
	baseVersion := "0"
	if ctx.Current != nil {
		if base, _, ok := strings.Cut(ctx.Current.Version, "-unstable-"); ok && base != "" {
			baseVersion = base
		}
	}
	version := fmt.Sprintf("%s-unstable-%s", baseVersion, dateStr)

	srcHash, err := ctx.prefetchGiteaRev(domain, owner, repo, commit)
	if err != nil {
		return Outcome{}, err
	}
	candidate := pin.Pin{
		Version: version,
		Src: &pin.Source{
			Fetcher: "gitea",
			Domain:  domain,
			Owner:   owner,
			Repo:    repo,
			Rev:     commit,
			Hash:    srcHash,
		},
	}
	fods := []FODSpec{
		{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"},
	}
	if err := ctx.resolveFODs(&candidate, fods); err != nil {
		return Outcome{}, err
	}
	if err := ctx.verifyDrv(candidate); err != nil {
		return Outcome{}, err
	}
	return ctx.updatePinOutcome(candidate, commitURL), nil
}

func fetchGiteaCommitDate(domain, owner, repo, commit string) (string, error) {
	url := fmt.Sprintf("https://%s/api/v1/repos/%s/%s/git/commits/%s", domain, owner, repo, commit)
	body, err := curl.Get(url)
	if err != nil {
		return "", fmt.Errorf("fetch Gitea commit %s: %w", commit, err)
	}
	var parsed struct {
		Commit struct {
			Committer struct {
				Date string `json:"date"`
			} `json:"committer"`
		} `json:"commit"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return "", fmt.Errorf("parse Gitea commit JSON: %w", err)
	}
	ts, err := time.Parse(time.RFC3339, parsed.Commit.Committer.Date)
	if err != nil {
		return "", fmt.Errorf("parse commit date %q: %w", parsed.Commit.Committer.Date, err)
	}
	return ts.UTC().Format("2006-01-02"), nil
}

type cloudflareIPResponse struct {
	Success bool `json:"success"`
	Result  struct {
		IPv4CIDRs []string `json:"ipv4_cidrs"`
		IPv6CIDRs []string `json:"ipv6_cidrs"`
		Etag      string   `json:"etag"`
	} `json:"result"`
}

func ValidateCloudflareIPs(raw []byte) (string, []byte, error) {
	var parsed cloudflareIPResponse
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return "", nil, fmt.Errorf("parse Cloudflare IPs JSON: %w", err)
	}
	if !parsed.Success || len(parsed.Result.IPv4CIDRs) == 0 || len(parsed.Result.IPv6CIDRs) == 0 || parsed.Result.Etag == "" {
		return "", nil, errors.New("Cloudflare IPs response failed validation")
	}
	for _, cidr := range append(slices.Clone(parsed.Result.IPv4CIDRs), parsed.Result.IPv6CIDRs...) {
		if cidr == "" {
			return "", nil, errors.New("Cloudflare IPs response contains empty CIDR")
		}
	}
	var pretty bytes.Buffer
	if err := json.Indent(&pretty, raw, "", "  "); err != nil {
		return "", nil, fmt.Errorf("format Cloudflare IPs JSON: %w", err)
	}
	pretty.WriteByte('\n')
	return parsed.Result.Etag, pretty.Bytes(), nil
}

func updateCloudflareIPRanges(ctx *Context) (Outcome, error) {
	targetPath := filepath.Join(ctx.Root, cloudflareIPsRelPath)
	currentRaw, err := os.ReadFile(targetPath)
	if err != nil {
		return Outcome{}, fmt.Errorf("read %s: %w", cloudflareIPsRelPath, err)
	}
	currentEtag, _, err := ValidateCloudflareIPs(currentRaw)
	if err != nil {
		return Outcome{}, fmt.Errorf("existing %s invalid: %w", cloudflareIPsRelPath, err)
	}

	upstreamRaw, err := curl.Get(cloudflareIPsEndpoint)
	if err != nil {
		return Outcome{}, err
	}
	latestEtag, formatted, err := ValidateCloudflareIPs(upstreamRaw)
	if err != nil {
		return Outcome{}, err
	}

	currentLabel := etagLabel(currentEtag)
	latestLabel := etagLabel(latestEtag)
	if !ctx.Force && currentEtag == latestEtag {
		return Outcome{Kind: OutcomeUpToDate, Version: latestLabel}, nil
	}
	if ctx.Mode == ModeCheck {
		return Outcome{Kind: OutcomeStale, Current: currentLabel, Latest: latestLabel}, nil
	}
	return Outcome{
		Kind:         OutcomeWriteFile,
		RelativePath: cloudflareIPsRelPath,
		Content:      formatted,
		Change: Change{
			Name: "cloudflare-ip-ranges",
			Line: FormatVersionChange("cloudflare-ip-ranges", currentLabel, latestLabel),
		},
	}, nil
}

func etagLabel(etag string) string {
	if len(etag) > 12 {
		etag = etag[:12]
	}
	return "etag-" + etag
}

func FormatVersionChange(name, oldVer, newVer string) string {
	if oldVer == "" {
		oldVer = "∅"
	}
	return fmt.Sprintf("%s: %s → %s", name, oldVer, newVer)
}

func pinVersionLabel(p *pin.Pin) string {
	if p == nil {
		return ""
	}
	if commit := p.Commit(); commit != "" {
		return fmt.Sprintf("%s (%s)", p.Version, shortCommit(commit))
	}
	return p.Version
}

func shortCommit(commit string) string {
	if len(commit) > shortCommitLength {
		return commit[:shortCommitLength]
	}
	return commit
}
