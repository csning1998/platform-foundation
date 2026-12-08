package vaultops

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"

	vaultapi "github.com/hashicorp/vault/api"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
)

type purgeVaultRecorder struct {
	server   *httptest.Server
	mu       sync.Mutex
	requests []string
}

func (r *purgeVaultRecorder) recorded() []string {
	r.mu.Lock()
	defer r.mu.Unlock()
	return slices.Clone(r.requests)
}

func newPurgeVaultRecorder(t *testing.T, absentPaths map[string]bool) (*purgeVaultRecorder, *vaultapi.Client) {
	t.Helper()
	rec := &purgeVaultRecorder{}
	rec.server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rec.mu.Lock()
		rec.requests = append(rec.requests, r.Method+" "+r.URL.Path)
		rec.mu.Unlock()

		w.Header().Set("Content-Type", "application/json")
		if r.Method == http.MethodGet && r.URL.Path == "/v1/sys/auth" {
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": map[string]any{
					"example-approle/":                map[string]any{"type": "example-approle"},
					"operator-cert/":                  map[string]any{"type": "cert"},
					"example-owner-spire-parent-jwt/": map[string]any{"type": "jwt"},
					"other-owner-jwt/":                map[string]any{"type": "jwt"},
				},
			})
			return
		}
		if r.Method == http.MethodDelete {
			if absentPaths[r.URL.Path] {
				w.WriteHeader(http.StatusNotFound)
				_, _ = w.Write([]byte(`{"errors":[]}`))
				return
			}
			w.WriteHeader(http.StatusNoContent)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	t.Cleanup(rec.server.Close)

	cfg := vaultapi.DefaultConfig()
	cfg.Address = rec.server.URL
	client, err := vaultapi.NewClient(cfg)
	if err != nil {
		t.Fatalf("vaultapi.NewClient: %v", err)
	}
	client.SetToken("test-token")
	return rec, client
}

func TestNewBastionPurgeSpec_CoversPrefixAndKnownRoles(t *testing.T) {
	spec := NewBastionPurgeSpec("example-owner", "example-approle", "example-pki")
	wantPrefix := "example-owner-"
	if spec.Prefix != wantPrefix {
		t.Fatalf("Prefix = %q, want %q", spec.Prefix, wantPrefix)
	}
	if spec.AppRoleMount != "example-approle" || spec.PKIMount != "example-pki" {
		t.Errorf("mounts = (%q, %q), want (example-approle, example-pki)", spec.AppRoleMount, spec.PKIMount)
	}
	wantAppRole := "example-owner-spire-parent-upstream-authority"
	if !slices.Contains(spec.KnownAppRoles, wantAppRole) {
		t.Errorf("KnownAppRoles = %v, want %q", spec.KnownAppRoles, wantAppRole)
	}
	for _, role := range []string{
		"example-owner-haproxy-frontend",
		"example-owner-spire-parent",
		"example-owner-vault-downstream-frontend",
	} {
		if !slices.Contains(spec.KnownPKIRoles, role) {
			t.Errorf("KnownPKIRoles = %v, want %q", spec.KnownPKIRoles, role)
		}
	}
	for _, role := range append(slices.Clone(spec.KnownAppRoles), spec.KnownPKIRoles...) {
		if !strings.HasPrefix(role, spec.Prefix) {
			t.Errorf("role %q lacks prefix %q", role, spec.Prefix)
		}
	}
}

func TestPurgeBastionResiduals_DeletesMatchingAuthMountsAndKnownRolesWithoutTouchingSecrets(t *testing.T) {
	rec, client := newPurgeVaultRecorder(t, map[string]bool{
		"/v1/example-pki/roles/example-owner-absent": true,
	})
	spec := PurgeSpec{
		Prefix:        "example-owner-",
		AppRoleMount:  "example-approle",
		PKIMount:      "example-pki",
		KnownAppRoles: []string{"example-owner-spire-parent-upstream-authority"},
		KnownPKIRoles: []string{"example-owner-spire-parent", "example-owner-absent"},
	}

	deleted, err := PurgeBastionResiduals(context.Background(), client, spec)
	if err != nil {
		t.Fatalf("PurgeBastionResiduals: %v", err)
	}

	for _, wantPath := range []string{
		"sys/auth/example-owner-spire-parent-jwt",
		"auth/example-approle/role/example-owner-spire-parent-upstream-authority",
		"example-pki/roles/example-owner-spire-parent",
	} {
		if !slices.Contains(deleted, wantPath) {
			t.Errorf("deleted = %v, want %q", deleted, wantPath)
		}
		if !slices.Contains(rec.recorded(), "DELETE /v1/"+wantPath) {
			t.Errorf("requests = %v, want DELETE /v1/%s", rec.recorded(), wantPath)
		}
	}
	if slices.Contains(deleted, "example-pki/roles/example-owner-absent") {
		t.Errorf("deleted = %v, want 404 role excluded", deleted)
	}
	for _, req := range rec.recorded() {
		if strings.Contains(req, "/v1/secret/") || strings.Contains(req, "other-owner-jwt") {
			t.Errorf("unexpected request %q", req)
		}
	}
}

func TestPurgeBastionResiduals_RejectsEmptyPrefix(t *testing.T) {
	_, client := newPurgeVaultRecorder(t, nil)
	_, err := PurgeBastionResiduals(context.Background(), client, PurgeSpec{Prefix: ""})
	if !errors.Is(err, ErrInvalidPurgePrefix) {
		t.Errorf("PurgeBastionResiduals error = %v, want ErrInvalidPurgePrefix", err)
	}
}

func TestPurgeBastionResiduals_SkipsRolesOutsidePrefix(t *testing.T) {
	rec, client := newPurgeVaultRecorder(t, nil)
	spec := PurgeSpec{
		Prefix:        "example-owner-",
		AppRoleMount:  "example-approle",
		PKIMount:      "example-pki",
		KnownAppRoles: []string{"other-owner-role"},
		KnownPKIRoles: []string{"other-owner-pki"},
	}
	if _, err := PurgeBastionResiduals(context.Background(), client, spec); err != nil {
		t.Fatalf("PurgeBastionResiduals: %v", err)
	}
	for _, req := range rec.recorded() {
		if strings.Contains(req, "other-owner-role") || strings.Contains(req, "other-owner-pki") {
			t.Errorf("unexpected delete for out-of-prefix role: %q", req)
		}
	}
}

func TestDefaultBastionPurgeSpec_UsesProjectCodePrefix(t *testing.T) {
	spec := DefaultBastionPurgeSpec()
	if spec.Prefix != config.ProjectCode+"-" {
		t.Errorf("Prefix = %q, want %q", spec.Prefix, config.ProjectCode+"-")
	}
	if spec.AppRoleMount == "" || spec.PKIMount == "" {
		t.Errorf("mounts = (%q, %q), want non-empty", spec.AppRoleMount, spec.PKIMount)
	}
	if len(spec.KnownAppRoles) == 0 || len(spec.KnownPKIRoles) == 0 {
		t.Errorf("known roles empty: app=%v pki=%v", spec.KnownAppRoles, spec.KnownPKIRoles)
	}
}

func TestPurgeBastionResiduals_PropagatesListAuthError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()

	cfg := vaultapi.DefaultConfig()
	cfg.Address = srv.URL
	client, err := vaultapi.NewClient(cfg)
	if err != nil {
		t.Fatalf("vaultapi.NewClient: %v", err)
	}
	client.SetToken("test-token")

	_, err = PurgeBastionResiduals(context.Background(), client, NewBastionPurgeSpec("example-owner", "example-approle", "example-pki"))
	if err == nil || !strings.Contains(err.Error(), "list sys/auth") {
		t.Fatalf("PurgeBastionResiduals error = %v, want error containing %q", err, "list sys/auth")
	}
}

func TestPurgeBastionResiduals_PropagatesDisableAuthError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.Method == http.MethodGet && r.URL.Path == "/v1/sys/auth" {
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": map[string]any{
					"example-owner-jwt/": map[string]any{"type": "jwt"},
				},
			})
			return
		}
		if r.Method == http.MethodDelete && r.URL.Path == "/v1/sys/auth/example-owner-jwt" {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	cfg := vaultapi.DefaultConfig()
	cfg.Address = srv.URL
	client, err := vaultapi.NewClient(cfg)
	if err != nil {
		t.Fatalf("vaultapi.NewClient: %v", err)
	}
	client.SetToken("test-token")

	_, err = PurgeBastionResiduals(context.Background(), client, NewBastionPurgeSpec("example-owner", "example-approle", "example-pki"))
	if err == nil || !strings.Contains(err.Error(), "disable auth") {
		t.Fatalf("PurgeBastionResiduals error = %v, want error containing %q", err, "disable auth")
	}
}

func TestPurgeBastionResiduals_PropagatesRoleDeleteError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.Method == http.MethodGet && r.URL.Path == "/v1/sys/auth" {
			_ = json.NewEncoder(w).Encode(map[string]any{"data": map[string]any{}})
			return
		}
		if r.Method == http.MethodDelete && r.URL.Path == "/v1/example-pki/roles/example-owner-broken" {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	cfg := vaultapi.DefaultConfig()
	cfg.Address = srv.URL
	client, err := vaultapi.NewClient(cfg)
	if err != nil {
		t.Fatalf("vaultapi.NewClient: %v", err)
	}
	client.SetToken("test-token")

	spec := PurgeSpec{
		Prefix:        "example-owner-",
		AppRoleMount:  "example-approle",
		PKIMount:      "example-pki",
		KnownPKIRoles: []string{"example-owner-broken"},
	}
	_, err = PurgeBastionResiduals(context.Background(), client, spec)
	if err == nil || !strings.Contains(err.Error(), "delete example-pki/roles/example-owner-broken") {
		t.Fatalf("PurgeBastionResiduals error = %v, want error containing %q", err, "delete example-pki/roles/example-owner-broken")
	}
}
