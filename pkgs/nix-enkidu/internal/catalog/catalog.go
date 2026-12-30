package catalog

import (
	"cmp"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"net/url"
	"os"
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
	DefaultManifestName = "enkidu.toml"
	nixConcurrency      = 8
	shortCommitLength   = 7
)

var (
	fodCargo = FODSpec{HashName: "cargoHash", Subpath: "cargoDeps.vendorStaging"}
	fodGoMod = FODSpec{HashName: "vendorHash", Subpath: "goModules"}
	fodNpm   = FODSpec{HashName: "npmDeps", Subpath: "npmDeps"}
	fodPnpm  = FODSpec{HashName: "pnpmDeps", Subpath: "pnpmDeps"}
)

type OutcomeKind int

const (
	OutcomeUpToDate OutcomeKind = iota
	OutcomeStale
	OutcomeUpdatePin
)

type Outcome struct {
	Kind   OutcomeKind
	Pin    pin.Pin
	Change Change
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
	Private     bool              `toml:"private"`
	Branch      string            `toml:"branch"`
	BaseVersion string            `toml:"base_version"`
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
	if spec.Private && spec.Source != "gitea-branch" {
		return Entry{}, errors.New("private requires gitea-branch")
	}
	tagPrefix := "v"
	if spec.TagPrefix != nil {
		tagPrefix = *spec.TagPrefix
	}
	fods, err := parseFODSpecs(spec.FODs)
	if err != nil {
		return Entry{}, err
	}

	owner, repo, err := splitRepo(spec.Repo)
	if err != nil {
		return Entry{}, err
	}
	switch spec.Source {
	case "github-release":
		return Entry{
			Name:    name,
			Handler: githubReleaseSource(owner, repo, tagPrefix, spec.Prerelease, spec.ExtraAssets, fods...),
		}, nil

	case "github-tag":
		return Entry{
			Name:    name,
			Handler: githubTagSource(owner, repo, tagPrefix, fods...),
		}, nil

	case "github-branch", "gitea-branch":
		if spec.Branch == "" {
			return Entry{}, fmt.Errorf("%s requires branch", spec.Source)
		}
		src := pin.Source{Fetcher: "github", Owner: owner, Repo: repo}
		if spec.Source == "gitea-branch" {
			if spec.Domain == "" {
				return Entry{}, errors.New("gitea-branch requires domain")
			}
			src.Fetcher, src.Domain = "gitea", spec.Domain
			if spec.Private {
				src.Fetcher = "gitea-private"
			}
		}
		return Entry{
			Name:    name,
			Handler: branchSource(src, spec.Branch, cmp.Or(spec.BaseVersion, "0"), fods...),
		}, nil

	case "github-binary":
		return buildBinaryEntry(name, tagPrefix, spec, func() (github.Release, error) {
			return fetchGitHubRelease(owner, repo, spec.Prerelease)
		})

	case "github-tag-binary":
		return buildBinaryEntry(name, tagPrefix, spec, func() (github.Release, error) {
			tag, _, err := github.LatestSemverTag(owner, repo, tagPrefix)
			if err != nil {
				return github.Release{}, err
			}
			return github.Release{
				Owner:   owner,
				Repo:    repo,
				Tag:     tag,
				HTMLURL: fmt.Sprintf("https://github.com/%s/%s/releases/tag/%s", owner, repo, tag),
			}, nil
		})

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

func parseFODSpecs(names []string) ([]FODSpec, error) {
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

func renderAssetTemplate(tmpl, version string) string {
	r := strings.NewReplacer(
		"{version}", version,
		"{version_dot}", strings.ReplaceAll(version, "+", "."),
	)
	return r.Replace(tmpl)
}

func (r *Registry) Names() []string {
	return slices.Clone(r.order)
}

type RunResult struct {
	Name    string
	Outcome Outcome
	Err     error
}

type Report struct {
	Changes []Change
	Errors  []string
}

type Context struct {
	Name     string
	Root     string
	EvalExpr string
	Current  *pin.Pin
	Force    bool
	Update   bool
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
	if !c.Update {
		return Outcome{
			Kind: OutcomeStale,
			Change: Change{
				Name:    c.Name,
				Line:    formatVersionChange(c.Name, current, latest),
				NoteURL: noteURL,
			},
		}, true
	}
	return Outcome{}, false
}

func (c *Context) checkCommit(src pin.Source, versionPrefix, noteURL string) (Outcome, bool) {
	current := ""
	if c.Current != nil && c.Current.Src != nil {
		current = commitLabel(*c.Current.Src)
		if c.Current.Src.Rev == src.Rev && c.Current.Src.Fetcher == src.Fetcher {
			_, date, _ := strings.Cut(c.Current.Version, "-unstable-")
			return c.checkVersion(versionPrefix+date, noteURL)
		}
	}
	if !c.Update {
		return Outcome{
			Kind: OutcomeStale,
			Change: Change{
				Name:    c.Name,
				Line:    formatVersionChange(c.Name, current, commitLabel(src)),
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

func (c *Context) prefetchRev(repoURL, rev string) (string, error) {
	c.setStage("prefetch")
	var hash string
	err := c.withNix(func() error {
		var err error
		hash, err = nixcmd.PrefetchRev(repoURL, rev)
		return err
	})
	return hash, err
}

func (c *Context) resolveFODs(candidate *pin.Pin, specs []FODSpec) error {
	if len(specs) == 0 {
		return nil
	}
	// Seed unknown hash keys with zero so nix eval succeeds while probing earlier FODs.
	candidate.Hashes = make(map[string]string, len(specs))
	for _, spec := range specs {
		candidate.Hashes[spec.HashName] = pin.ZeroSriHash
	}
	if !c.Force && c.Current != nil && c.Current.Src != nil {
		c.setStage("compare FOD inputs")
		err := c.withNix(func() error {
			return nixcmd.ReuseFODHashes(c.Root, c.EvalExpr, c.Name, *c.Current, candidate)
		})
		if err != nil {
			fmt.Fprintf(os.Stderr, "%s: cannot compare FOD inputs, recomputing: %v\n", c.Name, err)
		}
	}
	for _, spec := range specs {
		if candidate.Hashes[spec.HashName] != pin.ZeroSriHash {
			continue
		}
		c.setStage("FOD " + spec.HashName)
		var resolved string
		err := c.withNix(func() error {
			var err error
			resolved, err = nixcmd.ComputeFODHash(c.Root, c.EvalExpr, c.Name, spec.HashName, spec.Subpath, *candidate)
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
			Line:    formatVersionChange(c.Name, pinVersionLabel(c.Current), pinVersionLabel(&candidate)),
			NoteURL: noteURL,
		},
	}
}

func Run(r *Registry, base Context, pinFile *pin.File, pinsPath string, targets []string, progressOut io.Writer) (Report, error) {
	results, err := execute(r, base, pinFile, targets, progressOut)
	if err != nil {
		return Report{}, err
	}

	var report Report
	verifyInput := make(map[string]pin.Pin)
	for _, res := range results {
		if res.Err != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, res.Err))
			continue
		}
		switch res.Outcome.Kind {
		case OutcomeStale:
			report.Changes = append(report.Changes, res.Outcome.Change)
		case OutcomeUpdatePin:
			if existing, ok := pinFile.Packages[res.Name]; !ok || !existing.Equal(res.Outcome.Pin) {
				verifyInput[res.Name] = res.Outcome.Pin
			}
		}
	}
	if !base.Update {
		return report, nil
	}

	verifyErrs, err := nixcmd.VerifyPackagesDrvPaths(base.Root, base.EvalExpr, verifyInput)
	if err != nil {
		return report, err
	}

	for _, res := range results {
		if _, changed := verifyInput[res.Name]; !changed {
			continue
		}
		if verr := verifyErrs[res.Name]; verr != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("%s: %v", res.Name, verr))
			continue
		}
		pinFile.Packages[res.Name] = res.Outcome.Pin
		report.Changes = append(report.Changes, res.Outcome.Change)
	}

	if len(targets) == 0 {
		for _, name := range slices.Sorted(maps.Keys(pinFile.Packages)) {
			if _, tracked := r.entries[name]; tracked {
				continue
			}
			line := formatVersionChange(name, pinFile.Packages[name].Version, "∅")
			delete(pinFile.Packages, name)
			report.Changes = append(report.Changes, Change{Name: name, Line: line})
		}
	}

	if len(report.Changes) > 0 {
		encoded, err := pin.MarshalPretty(pinFile)
		if err != nil {
			return report, fmt.Errorf("marshal %s: %w", pinsPath, err)
		}
		if _, err := pin.WriteAtomic(pinsPath, encoded); err != nil {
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

func execute(r *Registry, base Context, pinFile *pin.File, targets []string, progressOut io.Writer) ([]RunResult, error) {
	selected, err := selectEntries(r, targets)
	if err != nil {
		return nil, err
	}

	label := "check"
	if base.Update {
		label = "update"
	}
	if progressOut != nil {
		base.progress = progress.New(progressOut, label, len(selected))
		defer base.progress.Finish()
	}

	results := make([]RunResult, len(selected))
	base.nixSem = make(chan struct{}, nixConcurrency)

	var wg sync.WaitGroup
	for i, entry := range selected {
		wg.Add(1)
		go func(idx int, e Entry) {
			defer wg.Done()

			ctx := base
			ctx.Name = e.Name
			ctx.progress.Start(e.Name, "")
			if existing, ok := pinFile.Packages[e.Name]; ok {
				ctx.Current = &existing
			}
			outcome, err := e.Handler(&ctx)
			results[idx] = RunResult{
				Name:    e.Name,
				Outcome: outcome,
				Err:     err,
			}
			ctx.progress.Done(e.Name)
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

func buildBinaryEntry(name, tagPrefix string, spec packageSpec, resolve func() (github.Release, error)) (Entry, error) {
	if spec.Asset != "" && len(spec.Assets) > 0 {
		return Entry{}, errors.New("specify either asset or assets, not both")
	}
	if spec.Asset == "" && len(spec.Assets) == 0 {
		return Entry{}, fmt.Errorf("%s requires asset or assets", spec.Source)
	}
	return Entry{
		Name:    name,
		Handler: githubBinaryHandler(tagPrefix, resolve, spec.Asset, spec.Assets, spec.ExtraAssets),
	}, nil
}

func resolveExtraAssets(ctx *Context, release *github.Release, version string, extraAssets map[string]string) (map[string]pin.Source, error) {
	if len(extraAssets) == 0 {
		return nil, nil
	}
	extra := make(map[string]pin.Source, len(extraAssets))
	for key, tmpl := range extraAssets {
		asset, err := release.ResolveAsset(renderAssetTemplate(tmpl, version))
		if err != nil {
			return nil, err
		}
		assetHash, err := ctx.prefetchAsset(asset)
		if err != nil {
			return nil, err
		}
		extra[key] = pin.Source{
			Fetcher: "url",
			URL:     asset.URL,
			Hash:    assetHash,
		}
	}
	return extra, nil
}

func githubBinaryHandler(
	tagPrefix string,
	resolve func() (github.Release, error),
	assetTmpl string,
	assetTmpls map[string]string,
	extraAssets map[string]string,
) Handler {
	return func(ctx *Context) (Outcome, error) {
		release, err := resolve()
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
		candidate := pin.Pin{Version: version}
		if assetTmpl != "" {
			asset, err := release.ResolveAsset(renderAssetTemplate(assetTmpl, version))
			if err != nil {
				return Outcome{}, err
			}
			hash, err := ctx.prefetchAsset(asset)
			if err != nil {
				return Outcome{}, err
			}
			candidate.Src = &pin.Source{
				Fetcher: "url",
				URL:     asset.URL,
				Hash:    hash,
			}
		} else {
			sources := make(map[string]pin.Source, len(assetTmpls))
			for arch, tmpl := range assetTmpls {
				asset, err := release.ResolveAsset(renderAssetTemplate(tmpl, version))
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
			candidate.Sources = sources
		}
		extra, err := resolveExtraAssets(ctx, &release, version, extraAssets)
		if err != nil {
			return Outcome{}, err
		}
		candidate.Extra = extra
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
		hash, err := ctx.prefetchRev(fmt.Sprintf("https://github.com/%s/%s", owner, repo), "refs/tags/"+tag)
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
		extra, err := resolveExtraAssets(ctx, release, version, extraAssets)
		if err != nil {
			return Outcome{}, err
		}
		candidate.Extra = extra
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

func branchSource(repo pin.Source, branch, baseVersion string, fods ...FODSpec) Handler {
	repoURL := fmt.Sprintf("https://%s/%s/%s", cmp.Or(repo.Domain, "github.com"), repo.Owner, repo.Repo)
	apiURL := fmt.Sprintf("https://%s/api/v1/repos/%s/%s", repo.Domain, repo.Owner, repo.Repo)
	ref := "refs/heads/" + branch
	versionPrefix := baseVersion + "-unstable-"
	return func(ctx *Context) (Outcome, error) {
		src := repo
		archiveBase := repoURL
		var date string
		var err error
		switch repo.Fetcher {
		case "gitea-private":
			archiveBase = apiURL
			src.Rev, date, err = fetchGiteaCommit(apiURL, ref, httpx.GetWithNetrc)
		default:
			src.Rev, err = githttp.ResolveRef(repoURL, ref)
		}
		if err != nil {
			return Outcome{}, err
		}
		commitURL := repoURL + "/commit/" + src.Rev
		if out, done := ctx.checkCommit(src, versionPrefix, commitURL); done {
			return out, nil
		}

		switch repo.Fetcher {
		case "github":
			date, err = github.CommitDate(repo.Owner, repo.Repo, src.Rev)
		case "gitea":
			_, date, err = fetchGiteaCommit(apiURL, src.Rev, httpx.Get)
		}
		if err != nil {
			return Outcome{}, err
		}

		src.Hash, err = ctx.prefetchRev(archiveBase, src.Rev)
		if err != nil {
			return Outcome{}, err
		}
		candidate := pin.Pin{Version: versionPrefix + date, Src: &src}
		if err := ctx.resolveFODs(&candidate, fods); err != nil {
			return Outcome{}, err
		}
		return ctx.updatePinOutcome(candidate, commitURL), nil
	}
}

func fetchGiteaCommit(apiURL, ref string, get func(string) ([]byte, error)) (string, string, error) {
	body, err := get(apiURL + "/git/commits/" + url.PathEscape(ref))
	if err != nil {
		return "", "", fmt.Errorf("fetch Gitea commit %s: %w", ref, err)
	}
	var parsed struct {
		SHA    string `json:"sha"`
		Commit struct {
			Committer struct {
				Date string `json:"date"`
			} `json:"committer"`
		} `json:"commit"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return "", "", fmt.Errorf("parse Gitea commit JSON: %w", err)
	}
	if !githttp.IsHexOID(parsed.SHA) {
		return "", "", errors.New("invalid Gitea commit SHA")
	}
	ts, err := time.Parse(time.RFC3339, parsed.Commit.Committer.Date)
	if err != nil {
		return "", "", fmt.Errorf("parse commit date %q: %w", parsed.Commit.Committer.Date, err)
	}
	return parsed.SHA, ts.UTC().Format("2006-01-02"), nil
}

func formatVersionChange(name, oldVer, newVer string) string {
	if oldVer == "" {
		oldVer = "∅"
	}
	return fmt.Sprintf("%s: %s → %s", name, oldVer, newVer)
}

func pinVersionLabel(p *pin.Pin) string {
	if p == nil {
		return ""
	}
	if p.Commit() != "" {
		return fmt.Sprintf("%s (%s)", p.Version, commitLabel(*p.Src))
	}
	return p.Version
}

func commitLabel(src pin.Source) string {
	commit := src.Rev
	if len(commit) > shortCommitLength {
		commit = commit[:shortCommitLength]
	}
	if src.Fetcher == "gitea-private" {
		return commit + " private"
	}
	return commit
}
