package curl

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"strings"
)

const (
	connectTimeoutSeconds = "30"
	requestTimeoutSeconds = "120"
)

func Get(url string) ([]byte, error) {
	return run(url, nil, "")
}

// RedirectURL performs a single non-following HEAD request and returns the redirect target URL.
func RedirectURL(url string) (string, error) {
	args := []string{
		"--silent",
		"--show-error",
		"--head",
		"--retry", "2",
		"--connect-timeout", connectTimeoutSeconds,
		"--max-time", requestTimeoutSeconds,
		"--output", os.DevNull,
		"--write-out", "%{http_code}\n%{redirect_url}",
		"--", url,
	}
	cmd := exec.Command("curl", args...)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("curl HEAD %s failed (%w): %s", url, err, strings.TrimSpace(stderr.String()))
	}
	code, target, ok := strings.Cut(strings.TrimRight(stdout.String(), "\r\n"), "\n")
	if !ok {
		return "", fmt.Errorf("unexpected curl redirect output for %s: %q", url, stdout.String())
	}
	if target == "" || (code != "301" && code != "302" && code != "307" && code != "308") {
		return "", fmt.Errorf("expected redirect for %s, got HTTP %s (%q)", url, code, target)
	}
	return target, nil
}

func GetGitHub(url string) ([]byte, error) {
	headers := []string{
		"Accept: application/vnd.github+json",
		"X-GitHub-Api-Version: 2022-11-28",
		"User-Agent: nixos-config-nix-enkidu",
	}
	token := strings.TrimSpace(os.Getenv("GITHUB_TOKEN"))
	if token == "" {
		token = strings.TrimSpace(os.Getenv("GH_TOKEN"))
	}
	var config string
	if token != "" {
		config = fmt.Sprintf("header = \"Authorization: Bearer %s\"\n", escapeConfig(token))
	}
	return run(url, headers, config)
}

func run(url string, headers []string, config string) ([]byte, error) {
	args := []string{
		"--fail",
		"--silent",
		"--show-error",
		"--location",
		"--retry", "2",
		"--connect-timeout", connectTimeoutSeconds,
		"--max-time", requestTimeoutSeconds,
	}
	for _, h := range headers {
		args = append(args, "--header", h)
	}
	if config != "" {
		args = append(args, "--config", "-")
	}
	args = append(args, "--", url)

	cmd := exec.Command("curl", args...)
	if config != "" {
		cmd.Stdin = strings.NewReader(config)
	}
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return nil, fmt.Errorf("curl %s failed (%w): %s", url, err, strings.TrimSpace(stderr.String()))
	}
	return stdout.Bytes(), nil
}

func escapeConfig(value string) string {
	replacer := strings.NewReplacer(
		`\`, `\\`,
		`"`, `\"`,
		"\n", `\n`,
		"\r", `\r`,
		"\t", `\t`,
	)
	return replacer.Replace(value)
}
