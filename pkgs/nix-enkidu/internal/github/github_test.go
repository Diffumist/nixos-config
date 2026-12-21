package github_test

import (
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/github"
)

func TestParseReleaseTagURL(t *testing.T) {
	got, err := github.ParseReleaseTagURL("https://github.com/concord-net/concord/releases/tag/v0.1.1%2B3")
	if err != nil || got != "v0.1.1+3" {
		t.Fatalf("got=%q err=%v, want v0.1.1+3", got, err)
	}
	if _, err := github.ParseReleaseTagURL("https://github.com/NickCao/ranet/releases"); err == nil {
		t.Fatal("expected error for URL without /releases/tag/")
	}
}

func TestParseLatestAtomTag(t *testing.T) {
	feed := []byte(`<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <link type="text/html" rel="alternate" href="https://github.com/komari-monitor/komari/releases"/>
  <entry>
    <link rel="alternate" type="text/html" href="https://github.com/komari-monitor/komari/releases/tag/Snapshot-2612221423"/>
  </entry>
  <entry>
    <link rel="alternate" type="text/html" href="https://github.com/komari-monitor/komari/releases/tag/1.7.0"/>
  </entry>
</feed>`)
	got, err := github.ParseLatestAtomTag(feed)
	if err != nil || got != "Snapshot-2612221423" {
		t.Fatalf("got=%q err=%v, want Snapshot-2612221423", got, err)
	}
}
