package httpx

import (
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"time"
)

const (
	userAgent  = "nix-enkidu"
	maxRetries = 2
)

var (
	sharedTransport = &http.Transport{
		Proxy: http.ProxyFromEnvironment,
		DialContext: (&net.Dialer{
			Timeout:   30 * time.Second,
			KeepAlive: 30 * time.Second,
		}).DialContext,
		ForceAttemptHTTP2:     true,
		MaxIdleConns:          64,
		MaxIdleConnsPerHost:   64,
		IdleConnTimeout:       90 * time.Second,
		TLSHandshakeTimeout:   30 * time.Second,
		ExpectContinueTimeout: 1 * time.Second,
	}

	defaultClient = &http.Client{
		Transport: sharedTransport,
		Timeout:   120 * time.Second,
	}

	noRedirectClient = &http.Client{
		Transport: sharedTransport,
		Timeout:   30 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
)

func Get(rawURL string) ([]byte, error) {
	return getWithHeaders(rawURL, nil)
}

func GetWithNetrc(rawURL string) ([]byte, error) {
	path, err := exec.Command("nix", "config", "show", "netrc-file").Output()
	if err != nil {
		return nil, fmt.Errorf("read Nix netrc-file setting: %w", err)
	}
	body, err := exec.Command("curl", "--disable", "--silent", "--show-error", "--fail",
		"--globoff", "--max-time", "120", "--netrc-file", strings.TrimSpace(string(path)), rawURL).Output()
	if exit, ok := err.(*exec.ExitError); ok {
		return nil, fmt.Errorf("GET %s with Nix netrc-file: %s", rawURL, strings.TrimSpace(string(exit.Stderr)))
	}
	return body, err
}

// HashURL streams rawURL over the shared HTTP/2 transport and returns its Nix SRI sha256 hash.
func HashURL(rawURL string) (string, error) {
	var lastErr error
	for attempt := range maxRetries + 1 {
		req, err := http.NewRequest(http.MethodGet, rawURL, nil)
		if err != nil {
			return "", fmt.Errorf("build GET request for %s: %w", rawURL, err)
		}
		req.Header.Set("User-Agent", userAgent)

		resp, err := defaultClient.Do(req)
		if err != nil {
			lastErr = fmt.Errorf("GET %s failed: %w", rawURL, err)
			if attempt < maxRetries {
				time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
				continue
			}
			return "", lastErr
		}
		if isRetryableStatus(resp.StatusCode) && attempt < maxRetries {
			_, _ = io.Copy(io.Discard, resp.Body)
			_ = resp.Body.Close()
			lastErr = fmt.Errorf("GET %s returned HTTP %d", rawURL, resp.StatusCode)
			time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
			continue
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			_, _ = io.Copy(io.Discard, resp.Body)
			_ = resp.Body.Close()
			return "", fmt.Errorf("GET %s returned HTTP %d", rawURL, resp.StatusCode)
		}

		h := sha256.New()
		_, copyErr := io.Copy(h, resp.Body)
		_ = resp.Body.Close()
		if copyErr != nil {
			lastErr = fmt.Errorf("hash response body for %s: %w", rawURL, copyErr)
			if attempt < maxRetries {
				time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
				continue
			}
			return "", lastErr
		}
		return "sha256-" + base64.StdEncoding.EncodeToString(h.Sum(nil)), nil
	}
	return "", lastErr
}

func GetGitHub(rawURL string) ([]byte, error) {
	headers := map[string]string{
		"Accept":               "application/vnd.github+json",
		"X-GitHub-Api-Version": "2022-11-28",
	}
	token := strings.TrimSpace(os.Getenv("GITHUB_TOKEN"))
	if token == "" {
		token = strings.TrimSpace(os.Getenv("GH_TOKEN"))
	}
	if token != "" {
		headers["Authorization"] = "Bearer " + token
	}
	return getWithHeaders(rawURL, headers)
}

// RedirectURL performs a single non-following HEAD request and returns the redirect target URL.
func RedirectURL(rawURL string) (string, error) {
	var lastErr error
	for attempt := range maxRetries + 1 {
		req, err := http.NewRequest(http.MethodHead, rawURL, nil)
		if err != nil {
			return "", fmt.Errorf("build HEAD request for %s: %w", rawURL, err)
		}
		req.Header.Set("User-Agent", userAgent)

		resp, err := noRedirectClient.Do(req)
		if err != nil {
			lastErr = fmt.Errorf("HEAD %s failed: %w", rawURL, err)
			if attempt < maxRetries {
				time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
				continue
			}
			return "", lastErr
		}
		_, _ = io.Copy(io.Discard, resp.Body)
		_ = resp.Body.Close()

		if isRetryableStatus(resp.StatusCode) && attempt < maxRetries {
			lastErr = fmt.Errorf("HEAD %s returned HTTP %d", rawURL, resp.StatusCode)
			time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
			continue
		}
		loc := resp.Header.Get("Location")
		if loc == "" || (resp.StatusCode != http.StatusMovedPermanently &&
			resp.StatusCode != http.StatusFound &&
			resp.StatusCode != http.StatusTemporaryRedirect &&
			resp.StatusCode != http.StatusPermanentRedirect) {
			return "", fmt.Errorf("expected redirect for %s, got HTTP %d (%q)", rawURL, resp.StatusCode, loc)
		}
		resolved, err := req.URL.Parse(loc)
		if err != nil {
			return "", fmt.Errorf("parse redirect Location %q for %s: %w", loc, rawURL, err)
		}
		return resolved.String(), nil
	}
	return "", lastErr
}

func getWithHeaders(rawURL string, headers map[string]string) ([]byte, error) {
	var lastErr error
	for attempt := range maxRetries + 1 {
		req, err := http.NewRequest(http.MethodGet, rawURL, nil)
		if err != nil {
			return nil, fmt.Errorf("build GET request for %s: %w", rawURL, err)
		}
		req.Header.Set("User-Agent", userAgent)
		for k, v := range headers {
			req.Header.Set(k, v)
		}

		resp, err := defaultClient.Do(req)
		if err != nil {
			lastErr = fmt.Errorf("GET %s failed: %w", rawURL, err)
			if attempt < maxRetries {
				time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
				continue
			}
			return nil, lastErr
		}
		body, readErr := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		if readErr != nil {
			lastErr = fmt.Errorf("read response body for %s: %w", rawURL, readErr)
			if attempt < maxRetries {
				time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
				continue
			}
			return nil, lastErr
		}

		if isRetryableStatus(resp.StatusCode) && attempt < maxRetries {
			lastErr = fmt.Errorf("GET %s returned HTTP %d", rawURL, resp.StatusCode)
			time.Sleep(time.Duration(attempt+1) * 300 * time.Millisecond)
			continue
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return nil, fmt.Errorf("GET %s returned HTTP %d", rawURL, resp.StatusCode)
		}
		return body, nil
	}
	return nil, lastErr
}

func isRetryableStatus(code int) bool {
	return code == http.StatusTooManyRequests || code >= 500
}
