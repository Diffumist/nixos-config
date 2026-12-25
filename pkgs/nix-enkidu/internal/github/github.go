package github

import (
	"encoding/json"
	"encoding/xml"
	"fmt"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/githttp"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/httpx"
	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/pin"
)

const (
	apiOrigin = "https://api.github.com"
	webOrigin = "https://github.com"
)

type Release struct {
	Owner   string
	Repo    string
	Tag     string
	HTMLURL string
	assets  map[string]Asset
}

type Asset struct {
	Name   string `json:"name"`
	URL    string `json:"browser_download_url"`
	Digest string `json:"digest"`
}

func (r Release) StripTag(prefix string) (string, error) {
	v, ok := strings.CutPrefix(r.Tag, prefix)
	if !ok {
		return "", fmt.Errorf("release tag %q does not start with %q", r.Tag, prefix)
	}
	return v, nil
}

// ResolveAsset returns asset metadata (including digest when GitHub REST API is available),
// falling back to the deterministic release download URL if the REST API is rate-limited.
func (r *Release) ResolveAsset(name string) (Asset, error) {
	if r.assets == nil {
		r.loadAssetsBestEffort()
	}
	if len(r.assets) > 0 {
		asset, ok := r.assets[name]
		if !ok {
			return Asset{}, fmt.Errorf("release %s has no asset named %q", r.Tag, name)
		}
		return asset, nil
	}
	return Asset{
		Name: name,
		URL:  fmt.Sprintf("%s/%s/%s/releases/download/%s/%s", webOrigin, r.Owner, r.Repo, r.Tag, name),
	}, nil
}

func (r *Release) loadAssetsBestEffort() {
	r.assets = make(map[string]Asset)
	apiURL := fmt.Sprintf("%s/repos/%s/%s/releases/tags/%s", apiOrigin, r.Owner, r.Repo, url.PathEscape(r.Tag))
	body, err := httpx.GetGitHub(apiURL)
	if err != nil {
		return
	}
	var parsed struct {
		Assets []Asset `json:"assets"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return
	}
	for _, a := range parsed.Assets {
		r.assets[a.Name] = a
	}
}

func (a Asset) DigestSri() (string, bool, error) {
	if a.Digest == "" {
		return "", false, nil
	}
	hexDigest, ok := strings.CutPrefix(a.Digest, "sha256:")
	if !ok {
		return "", false, fmt.Errorf("unsupported digest format %q for asset %s", a.Digest, a.Name)
	}
	sri, err := pin.SriFromHex(hexDigest)
	if err != nil {
		return "", false, fmt.Errorf("invalid digest for asset %s: %w", a.Name, err)
	}
	return sri, true, nil
}

// LatestRelease resolves the latest published GitHub Release tag via the web redirect
// (does not consume GitHub REST API rate limits and ignores tag-only commits without a Release).
func LatestRelease(owner, repo string) (Release, error) {
	latestURL := fmt.Sprintf("%s/%s/%s/releases/latest", webOrigin, owner, repo)
	target, err := httpx.RedirectURL(latestURL)
	if err != nil {
		return Release{}, fmt.Errorf("fetch latest release for %s/%s: %w", owner, repo, err)
	}
	tag, err := ParseReleaseTagURL(target)
	if err != nil {
		return Release{}, fmt.Errorf("latest release for %s/%s: %w", owner, repo, err)
	}
	return Release{
		Owner:   owner,
		Repo:    repo,
		Tag:     tag,
		HTMLURL: fmt.Sprintf("%s/%s/%s/releases/tag/%s", webOrigin, owner, repo, tag),
	}, nil
}

// LatestAnyRelease returns the newest release (including prereleases) via releases.atom
// without consuming GitHub REST API rate limits.
func LatestAnyRelease(owner, repo string) (Release, error) {
	atomURL := fmt.Sprintf("%s/%s/%s/releases.atom", webOrigin, owner, repo)
	body, err := httpx.Get(atomURL)
	if err != nil {
		return Release{}, fmt.Errorf("fetch releases feed for %s/%s: %w", owner, repo, err)
	}
	tag, err := ParseLatestAtomTag(body)
	if err != nil {
		return Release{}, fmt.Errorf("parse releases feed for %s/%s: %w", owner, repo, err)
	}
	return Release{
		Owner:   owner,
		Repo:    repo,
		Tag:     tag,
		HTMLURL: fmt.Sprintf("%s/%s/%s/releases/tag/%s", webOrigin, owner, repo, tag),
	}, nil
}

func ParseReleaseTagURL(rawURL string) (string, error) {
	_, rawTag, ok := strings.Cut(rawURL, "/releases/tag/")
	if !ok || rawTag == "" {
		return "", fmt.Errorf("URL %q does not point to a release tag", rawURL)
	}
	rawTag, _, _ = strings.Cut(rawTag, "?")
	rawTag, _, _ = strings.Cut(rawTag, "#")
	tag, err := url.PathUnescape(rawTag)
	if err != nil {
		return "", fmt.Errorf("unescape tag %q: %w", rawTag, err)
	}
	return tag, nil
}

func ParseLatestAtomTag(feedXML []byte) (string, error) {
	var feed struct {
		Entries []struct {
			Links []struct {
				Rel  string `xml:"rel,attr"`
				Href string `xml:"href,attr"`
			} `xml:"link"`
		} `xml:"entry"`
	}
	if err := xml.Unmarshal(feedXML, &feed); err != nil {
		return "", fmt.Errorf("decode atom XML: %w", err)
	}
	for _, entry := range feed.Entries {
		for _, link := range entry.Links {
			if link.Rel != "" && link.Rel != "alternate" {
				continue
			}
			if tag, err := ParseReleaseTagURL(link.Href); err == nil {
				return tag, nil
			}
		}
	}
	return "", fmt.Errorf("no release tag entry found in atom feed")
}

// LatestSemverTag resolves the highest numeric semver tag (e.g. v0.15.0) via Git Smart HTTP without hitting REST API limits.
func LatestSemverTag(owner, repo, prefix string) (string, string, error) {
	refs, err := githttp.FetchRefs(fmt.Sprintf("%s/%s/%s", webOrigin, owner, repo))
	if err != nil {
		return "", "", err
	}
	type candidate struct {
		tag     string
		version string
		parts   []int
	}
	var candidates []candidate
	for _, ref := range refs {
		rawTag, ok := strings.CutPrefix(ref.Name, "refs/tags/")
		if !ok || strings.HasSuffix(rawTag, "^{}") {
			continue
		}
		ver, ok := strings.CutPrefix(rawTag, prefix)
		if !ok {
			continue
		}
		parts, ok := parseNumericVersion(ver)
		if !ok {
			continue
		}
		candidates = append(candidates, candidate{tag: rawTag, version: ver, parts: parts})
	}
	if len(candidates) == 0 {
		return "", "", fmt.Errorf("no semver tags with prefix %q found for %s/%s", prefix, owner, repo)
	}
	sort.Slice(candidates, func(i, j int) bool {
		return compareVersionParts(candidates[i].parts, candidates[j].parts) < 0
	})
	best := candidates[len(candidates)-1]
	return best.tag, best.version, nil
}

// CommitDate uses the resolved SHA so the Atom feed and source refer to the same commit.
func CommitDate(owner, repo, commit string) (string, error) {
	atomURL := fmt.Sprintf("%s/%s/%s/commits/%s.atom", webOrigin, owner, repo, commit)
	body, err := httpx.Get(atomURL)
	if err != nil {
		return "", fmt.Errorf("fetch commits feed for %s/%s@%s: %w", owner, repo, commit, err)
	}
	return ParseCommitAtomDate(body, commit)
}

func ParseCommitAtomDate(feedXML []byte, commit string) (string, error) {
	var feed struct {
		Entries []struct {
			ID      string `xml:"id"`
			Updated string `xml:"updated"`
		} `xml:"entry"`
	}
	if err := xml.Unmarshal(feedXML, &feed); err != nil {
		return "", fmt.Errorf("decode commits atom XML: %w", err)
	}
	for _, entry := range feed.Entries {
		if !strings.HasSuffix(entry.ID, "/"+commit) {
			continue
		}
		ts, err := time.Parse(time.RFC3339, strings.TrimSpace(entry.Updated))
		if err != nil {
			return "", fmt.Errorf("parse commit date %q: %w", entry.Updated, err)
		}
		return ts.UTC().Format(time.DateOnly), nil
	}
	return "", fmt.Errorf("commit %s not found in Atom feed", commit)
}

func parseNumericVersion(version string) ([]int, bool) {
	if version == "" {
		return nil, false
	}
	segments := strings.Split(version, ".")
	parts := make([]int, len(segments))
	for i, seg := range segments {
		if seg == "" {
			return nil, false
		}
		n, err := strconv.Atoi(seg)
		if err != nil || n < 0 {
			return nil, false
		}
		parts[i] = n
	}
	return parts, true
}

func compareVersionParts(a, b []int) int {
	maxLen := max(len(a), len(b))
	for i := range maxLen {
		var av, bv int
		if i < len(a) {
			av = a[i]
		}
		if i < len(b) {
			bv = b[i]
		}
		if av != bv {
			if av < bv {
				return -1
			}
			return 1
		}
	}
	return 0
}
