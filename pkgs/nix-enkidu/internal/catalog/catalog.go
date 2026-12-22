package catalog

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/BurntSushi/toml"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/githttp"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/github"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/httpx"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/nixcmd"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/progress"
)

const (
	ManifestRelativePath  = "pkgs/enkidu.toml"
	nixConcurrency        = 8
	shortCommitLength     = 7
	cloudflareIPsRelPath  = "pkgs/cloudflare-ip-ranges/ips.json"
	cloudflareIPsEndpoint = "https://api.cloudflare.com/client/v4/ips"
)

var (
	fodCargo = FODSpec{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"}
	fodGoMod = FODSpec{HashName: "vendorHash", Subpath: "goModules"}
	fodNpm   = FODSpec{HashName: "npmDeps", Subpath: "npmDeps"}
	fodPnpm  = FODSpec{HashName: "pnpmDeps", Subpath: "pnpmDeps"}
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

type packageSpec struct {
	Source      string            `toml:"source"`
	Repo        string            `toml:"repo"`
	Domain      string            `toml:"domain"`
	Branch      string            `toml:"branch"`
	TagPrefix   *string           `toml:"tag_prefix"`
	Prerelease  bool              `toml:"prerelease"`
	Asset       string            `toml:"asset"`
	Assets      map[string]string `toml:"assets"`
	ExtraAssets map[string]string `toml:"extra_assets"`
	FODs        []string          `toml:"fods"`
}

func LoadRegistry(path string) (*Registry, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("read %s: %w", path, err)
	}
	return ParseRegistry(raw)
}

func ParseRegistry(raw []byte) (*Registry, error) {
	var specs map[string]packageSpec
	md, err := toml.Decode(string(raw), &specs)
	if err != nil {
		return nil, fmt.Errorf("parse TOML manifest: %w", err)
	}
	if undecoded := md.Undecoded(); len(undecoded) > 0 {
		keys := make([]string, len(undecoded))
		for i, k := range undecoded {
			keys[i] = k.String()
		}
		return nil, fmt.Errorf("unknown manifest key(s): %s", strings.Join(keys, ", "))
	}

	r := &Registry{entries: make(map[string]Entry, len(specs))}
	for name, spec := range specs {
		entry, err := buildEntry(name, spec)
		if err != nil {
			return nil, fmt.Errorf("package %q: %w", name, err)
		}
		r.entries[name] = entry
		r.order = append(r.order, name)
	}
	slices.Sort(r.order)
	return r, nil
}

func buildEntry(name string, spec packageSpec) (Entry, error) {
	tagPrefix := "v"
	if spec.TagPrefix != nil {
		tagPrefix = *spec.TagPrefix
	}
	fods, err := ParseFODSpecs(spec.FODs)
	if err != nil {
		return Entry{}, err
	}

	switch spec.Source {
	case "github-release":
		owner, repo, err := splitRepo(spec.Repo)
		if err != nil {
			return Entry{}, err
		}
		return Entry{
			Name:    name,
			InPins:  true,
			Handler: githubReleaseSource(owner, repo, tagPrefix, spec.Prerelease, spec.ExtraAssets, fods...),
		}, nil

	case "github-tag":
		owner, repo, err := splitRepo(spec.Repo)
		if err != nil {
			return Entry{}, err
		}
		return Entry{
			Name:    name,
			InPins:  true,
			Handler: githubTagSource(owner, repo, tagPrefix, fods...),
		}, nil

	case "github-binary":
		owner, repo, err := splitRepo(spec.Repo)
		if err != nil {
			return Entry{}, err
		}
		if spec.Asset != "" && len(spec.Assets) > 0 {
			return Entry{}, errors.New("specify either asset or assets, not both")
		}
		if spec.Asset != "" {
			return Entry{
				Name:    name,
				InPins:  true,
				Handler: githubBinaryRelease(owner, repo, tagPrefix, spec.Prerelease, spec.Asset),
			}, nil
		}
		if len(spec.Assets) > 0 {
			return Entry{
				Name:    name,
				InPins:  true,
				Handler: githubMultiArchRelease(owner, repo, tagPrefix, spec.Prerelease, spec.Assets),
			}, nil
		}
		return Entry{}, errors.New("github-binary requires asset or assets")

	case "gitea-branch":
		owner, repo, err := splitRepo(spec.Repo)
		if err != nil {
			return Entry{}, err
		}
		if spec.Domain == "" || spec.Branch == "" {
			return Entry{}, errors.New("gitea-branch requires domain and branch")
		}
		return Entry{
			Name:    name,
			InPins:  true,
			Handler: giteaBranchSource(spec.Domain, owner, repo, spec.Branch, fods...),
		}, nil

	case "monitor-hub":
		return Entry{Name: name, InPins: true, Handler: updateMonitorHub}, nil

	case "cloudflare-ips":
		return Entry{Name: name, InPins: false, Handler: updateCloudflareIPRanges}, nil

	default:
		return Entry{}, fmt.Errorf("unknown source %q", spec.Source)
	}
}

func splitRepo(raw string) (string, string, error) {
	owner, repo, ok := strings.Cut(raw, "/")
	if !ok || owner == "" || repo == "" || strings.Contains(repo, "/") {
		return "", "", fmt.Errorf("invalid repo %q, expected owner/repo", raw)
	}
	return owner, repo, nil
}

func ParseFODSpecs(names []string) ([]FODSpec, error) {
	if len(names) == 0 {
		return nil, nil
	}
	specs := make([]FODSpec, 0, len(names))
	for _, raw := range names {
		switch raw {
		case "cargo":
			specs = append(specs, fodCargo)
		case "gomod":
			specs = append(specs, fodGoMod)
		case "npm":
			specs = append(specs, fodNpm)
		case "pnpm":
			specs = append(specs, fodPnpm)
		default:
			hashName, subpath, ok := strings.Cut(raw, "=")
			if !ok || hashName == "" || subpath == "" {
				return nil, fmt.Errorf("unknown FOD spec %q (use cargo, gomod, npm, pnpm, or hashName=subpath)", raw)
			}
			specs = append(specs, FODSpec{HashName: hashName, Subpath: subpath})
		}
	}
	return specs, nil
}

func RenderAssetTemplate(tmpl, version string) string {
	r := strings.NewReplacer(
		"{version}", version,
		"{version_dot}", strings.ReplaceAll(version, "+", "."),
	)
	return r.Replace(tmpl)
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
	Changes []Change
	Errors  []string
}

type UpdateReport struct {
	Changes []Change
	Errors  []string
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
		return Outcome{Kind: OutcomeUpToDate}, true
	}
	if c.Mode == ModeCheck {
		return Outcome{
			Kind: OutcomeStale,
			Change: Change{
				Name:    c.Name,
				Line:    FormatVersionChange(c.Name, current, latest),
				NoteURL: noteURL,
			},
		}, true
	}
	return Outcome{}, false
}

func (c *Context) checkCommit(latestCommit, noteURL string) (Outcome, bool) {
	currentCommit := ""
	if c.Current != nil {
		currentCommit = c.Current.Commit()
	}
	if !c.Force && currentCommit == latestCommit {
		return Outcome{Kind: OutcomeUpToDate}, true
	}
	if c.Mode == ModeCheck {
		return Outcome{
			Kind: OutcomeStale,
			Change: Change{
				Name:    c.Name,
				Line:    FormatVersionChange(c.Name, shortCommit(currentCommit), shortCommit(latestCommit)),
				NoteURL: noteURL,
			},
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
	c.setStage("download")
	return httpx.HashURL(asset.URL)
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
			report.Changes = append(report.Changes, res.Outcome.Change)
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
	verifyInput := make(map[string]pin.Pin)
	for _, res := range results {
		if res.Err != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, res.Err))
			continue
		}
		if res.Outcome.Kind != OutcomeUpdatePin {
			continue
		}
		existing, exists := pinFile.Packages[res.Name]
		if !exists || !existing.Equal(res.Outcome.Pin) {
			verifyInput[res.Name] = res.Outcome.Pin
		}
	}

	var verifyErrs map[string]error
	if len(verifyInput) > 0 {
		verifyErrs, err = nixcmd.VerifyPackagesDrvPaths(root, verifyInput)
		if err != nil {
			return report, err
		}
	}

	pinsDirty := false
	for _, res := range results {
		if res.Err != nil {
			continue
		}
		switch res.Outcome.Kind {
		case OutcomeUpdatePin:
			if _, changed := verifyInput[res.Name]; !changed {
				continue
			}
			if verr := verifyErrs[res.Name]; verr != nil {
				report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, verr))
				continue
			}
			pinFile.Packages[res.Name] = res.Outcome.Pin
			pinsDirty = true
			report.Changes = append(report.Changes, res.Outcome.Change)
		case OutcomeWriteFile:
			changed, err := pin.WriteAtomic(filepath.Join(root, res.Outcome.RelativePath), res.Outcome.Content)
			if err != nil {
				report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, err))
				continue
			}
			if changed {
				report.Changes = append(report.Changes, res.Outcome.Change)
			}
		}
	}

	if pinsDirty {
		encoded, err := pin.MarshalPretty(pinFile)
		if err != nil {
			return report, fmt.Errorf("marshal %s: %w", pin.RelativePath, err)
		}
		if _, err := pin.WriteAtomic(filepath.Join(root, pin.RelativePath), encoded); err != nil {
			return report, err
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
	nixSem := make(chan struct{}, nixConcurrency)

	var wg sync.WaitGroup
	for i, entry := range selected {
		wg.Add(1)
		go func(idx int, e Entry) {
			defer wg.Done()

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
			tracker.Done(e.Name)
		}(i, entry)
	}
	wg.Wait()
	return results, nil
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

// --- Declarative updaters ---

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

func githubBinaryRelease(owner, repo, tagPrefix string, includePrerelease bool, assetTmpl string) Handler {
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
		asset, err := release.ResolveAsset(RenderAssetTemplate(assetTmpl, version))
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
		return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
	}
}

func githubMultiArchRelease(owner, repo, tagPrefix string, includePrerelease bool, assetTmpls map[string]string) Handler {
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
		sources := make(map[string]pin.Source, len(assetTmpls))
		for arch, tmpl := range assetTmpls {
			asset, err := release.ResolveAsset(RenderAssetTemplate(tmpl, version))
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
		return ctx.updatePinOutcome(candidate, release.HTMLURL), nil
	}
}

func githubSource(
	owner, repo string,
	resolve func() (tag, version, noteURL string, release *github.Release, err error),
	extraAssets map[string]string,
	fods ...FODSpec,
) Handler {
	return func(ctx *Context) (Outcome, error) {
		tag, version, noteURL, release, err := resolve()
		if err != nil {
			return Outcome{}, err
		}
		if out, done := ctx.checkVersion(version, noteURL); done {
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
		if len(extraAssets) > 0 {
			candidate.Extra = make(map[string]pin.Source, len(extraAssets))
			for key, tmpl := range extraAssets {
				asset, err := release.ResolveAsset(RenderAssetTemplate(tmpl, version))
				if err != nil {
					return Outcome{}, err
				}
				assetHash, err := ctx.prefetchAsset(asset)
				if err != nil {
					return Outcome{}, err
				}
				candidate.Extra[key] = pin.Source{
					Fetcher: "url",
					URL:     asset.URL,
					Hash:    assetHash,
				}
			}
		}
		if err := ctx.resolveFODs(&candidate, fods); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, noteURL), nil
	}
}

func githubReleaseSource(owner, repo, tagPrefix string, includePrerelease bool, extraAssets map[string]string, fods ...FODSpec) Handler {
	return githubSource(owner, repo, func() (string, string, string, *github.Release, error) {
		release, err := fetchGitHubRelease(owner, repo, includePrerelease)
		if err != nil {
			return "", "", "", nil, err
		}
		version, err := extractVersion(release, tagPrefix)
		if err != nil {
			return "", "", "", nil, err
		}
		return release.Tag, version, release.HTMLURL, &release, nil
	}, extraAssets, fods...)
}

func githubTagSource(owner, repo, tagPrefix string, fods ...FODSpec) Handler {
	return githubSource(owner, repo, func() (string, string, string, *github.Release, error) {
		tag, version, err := github.LatestSemverTag(owner, repo, tagPrefix)
		if err != nil {
			return "", "", "", nil, err
		}
		tagURL := fmt.Sprintf("https://github.com/%s/%s/releases/tag/%s", owner, repo, tag)
		return tag, version, tagURL, nil, nil
	}, nil, fods...)
}

func giteaBranchSource(domain, owner, repo, branch string, fods ...FODSpec) Handler {
	return func(ctx *Context) (Outcome, error) {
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
		if err := ctx.resolveFODs(&candidate, fods); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, commitURL), nil
	}
}

func fetchGiteaCommitDate(domain, owner, repo, commit string) (string, error) {
	url := fmt.Sprintf("https://%s/api/v1/repos/%s/%s/git/commits/%s", domain, owner, repo, commit)
	body, err := httpx.Get(url)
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
	rawThemePin, err := httpx.Get(pinURL)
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
	if err := ctx.resolveFODs(&candidate, []FODSpec{fodNpm, fodCargo}); err != nil {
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

	upstreamRaw, err := httpx.Get(cloudflareIPsEndpoint)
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
		return Outcome{Kind: OutcomeUpToDate}, nil
	}
	change := Change{
		Name: "cloudflare-ip-ranges",
		Line: FormatVersionChange("cloudflare-ip-ranges", currentLabel, latestLabel),
	}
	if ctx.Mode == ModeCheck {
		return Outcome{Kind: OutcomeStale, Change: change}, nil
	}
	return Outcome{
		Kind:         OutcomeWriteFile,
		RelativePath: cloudflareIPsRelPath,
		Content:      formatted,
		Change:       change,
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
