package httpx_test

import (
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"

	"github.com/diffumist/nixos-config/pkgs/nix-enkidu/internal/httpx"
)

func TestGetRetriesTransient5xx(t *testing.T) {
	var attempts atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if attempts.Add(1) == 1 {
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		_, _ = w.Write([]byte("ok"))
	}))
	defer srv.Close()

	body, err := httpx.Get(srv.URL)
	if err != nil {
		t.Fatalf("Get: %v", err)
	}
	if string(body) != "ok" || attempts.Load() != 2 {
		t.Fatalf("body=%q attempts=%d", string(body), attempts.Load())
	}
}

func TestRedirectURL(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodHead {
			t.Errorf("expected HEAD, got %s", r.Method)
		}
		http.Redirect(w, r, "/owner/repo/releases/tag/v1.2.3", http.StatusFound)
	}))
	defer srv.Close()

	got, err := httpx.RedirectURL(srv.URL + "/owner/repo/releases/latest")
	if err != nil {
		t.Fatalf("RedirectURL: %v", err)
	}
	want := srv.URL + "/owner/repo/releases/tag/v1.2.3"
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
}

func TestHashURL(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	got, err := httpx.HashURL(srv.URL)
	if err != nil {
		t.Fatalf("HashURL: %v", err)
	}
	const want = "sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU="
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}
}
