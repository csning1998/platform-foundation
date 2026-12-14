package packerops

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	vaultapi "github.com/hashicorp/vault/api"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func newGuestCredentialClient(t *testing.T, data map[string]any) *vaultapi.Client {
	t.Helper()
	wantPath := "/v1/secret/data/" + config.ProjectCode + "/packer/guest-image"
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != wantPath {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"data": map[string]any{"data": data, "metadata": map[string]any{}}})
	}))
	t.Cleanup(srv.Close)
	cfg := vaultapi.DefaultConfig()
	cfg.Address = srv.URL
	client, err := vaultapi.NewClient(cfg)
	if err != nil {
		t.Fatalf("vaultapi.NewClient: %v", err)
	}
	client.SetToken("test-token")
	return client
}

func TestReadGuestCredentialEnv_ReturnsOneEntryPerField(t *testing.T) {
	client := newGuestCredentialClient(t, map[string]any{
		"ssh_username": "user", "ssh_password": "pass", "ssh_password_hash": "hash", "ssh_public_key_path": "/key.pub",
	})

	got, err := ReadGuestCredentialEnv(context.Background(), client)
	if err != nil {
		t.Fatalf("ReadGuestCredentialEnv: %v", err)
	}
	want := []string{
		"PKR_VAR_ssh_username=user", "PKR_VAR_ssh_password=pass",
		"PKR_VAR_ssh_password_hash=hash", "PKR_VAR_ssh_public_key_path=/key.pub",
	}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("ReadGuestCredentialEnv = %q, want %q", got, want)
	}
}

func TestReadGuestCredentialEnv_NamesTheMissingFieldWithoutValues(t *testing.T) {
	client := newGuestCredentialClient(t, map[string]any{"ssh_username": "user", "ssh_password": "secret-value"})

	_, err := ReadGuestCredentialEnv(context.Background(), client)
	if !errors.Is(err, ErrGuestCredentialMissing) || !strings.Contains(err.Error(), "ssh_password_hash") {
		t.Fatalf("ReadGuestCredentialEnv error = %v, want ErrGuestCredentialMissing naming ssh_password_hash", err)
	}
	if strings.Contains(err.Error(), "secret-value") {
		t.Errorf("ReadGuestCredentialEnv error %q contains a credential value", err)
	}
}

func TestClean_RemovesOnlyRequestedBaseOutput(t *testing.T) {
	dir := t.TempDir()
	mustMkdirAll(t, filepath.Join(dir, "output", "base-a"))
	mustMkdirAll(t, filepath.Join(dir, "output", "base-b"))

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "base-a", nil, t.TempDir(), out); err != nil {
		t.Fatalf("Clean: %v", err)
	}

	if _, err := os.Stat(filepath.Join(dir, "output", "base-a")); !os.IsNotExist(err) {
		t.Error("base-a output should have been removed")
	}
	if _, err := os.Stat(filepath.Join(dir, "output", "base-b")); err != nil {
		t.Error("base-b output should have survived Clean(\"base-a\")")
	}
}

func TestClean_IsIdempotentOnAlreadyMissingOutput(t *testing.T) {
	dir := t.TempDir()
	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "never-built", nil, t.TempDir(), out); err != nil {
		t.Errorf("Clean on a base with no output dir yet = %v, want nil (idempotent)", err)
	}
}

func TestCleanAll_TouchesNothingWithNoDiscoveredBases(t *testing.T) {
	dir := t.TempDir()
	mustMkdirAll(t, filepath.Join(dir, "output", "some-other-base"))

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "all", nil, t.TempDir(), out); err != nil {
		t.Fatalf("Clean(all, nil): %v", err)
	}

	if _, err := os.Stat(filepath.Join(dir, "output", "some-other-base")); err != nil {
		t.Error("output dir should have survived Clean(all) with no discovered bases")
	}
}

func TestCleanAll_RemovesEveryListedBase(t *testing.T) {
	dir := t.TempDir()
	mustMkdirAll(t, filepath.Join(dir, "output", "base-a"))
	mustMkdirAll(t, filepath.Join(dir, "output", "base-b"))
	mustMkdirAll(t, filepath.Join(dir, "output", "base-c"))

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "all", []string{"base-a", "base-b"}, t.TempDir(), out); err != nil {
		t.Fatalf("Clean(all, [base-a, base-b]): %v", err)
	}

	if _, err := os.Stat(filepath.Join(dir, "output", "base-a")); !os.IsNotExist(err) {
		t.Error("base-a output should have been removed")
	}
	if _, err := os.Stat(filepath.Join(dir, "output", "base-b")); !os.IsNotExist(err) {
		t.Error("base-b output should have been removed")
	}
	if _, err := os.Stat(filepath.Join(dir, "output", "base-c")); err != nil {
		t.Error("base-c output should have survived Clean(all) since it wasn't in allBases")
	}
}

func TestClean_RemovesNestedSubdirTargets(t *testing.T) {
	dir := t.TempDir()
	nested := filepath.Join(dir, "output", "services", "ubuntu", "26.04", "baremetal", "baremetal-vault")
	mustMkdirAll(t, nested)
	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "all", []string{"services/ubuntu/26.04/baremetal/baremetal-vault"}, t.TempDir(), out); err != nil {
		t.Fatalf("Clean(all, nested): %v", err)
	}
	if _, err := os.Stat(nested); !os.IsNotExist(err) {
		t.Errorf("nested output %s still exists after Clean", nested)
	}
}

func TestClean_RemovesSynthesizedServiceArtifactAndPreservesSibling(t *testing.T) {
	dir := t.TempDir()
	svcDir := filepath.Join(dir, "output", "services", "ubuntu-26.04")
	mustMkdirAll(t, svcDir)
	mustWriteFile(t, filepath.Join(svcDir, "vault-2.2.0.qcow2"), "vault")
	mustWriteFile(t, filepath.Join(svcDir, "vault-2.2.0.qcow2.sha256"), "sum")
	mustWriteFile(t, filepath.Join(svcDir, "etcd-3.5.14.qcow2"), "etcd")

	cacheDir := t.TempDir()
	mustWriteFile(t, filepath.Join(cacheDir, "keep.iso"), "iso")
	mustWriteFile(t, filepath.Join(cacheDir, "junk.txt"), "junk")

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "services/ubuntu-26.04/vault-2.2.0", nil, cacheDir, out); err != nil {
		t.Fatalf("Clean(services/ubuntu-26.04/vault-2.2.0): %v", err)
	}

	for _, removed := range []string{"vault-2.2.0.qcow2", "vault-2.2.0.qcow2.sha256"} {
		if _, err := os.Stat(filepath.Join(svcDir, removed)); !os.IsNotExist(err) {
			t.Errorf("%s should have been removed, stat err = %v", removed, err)
		}
	}
	if _, err := os.Stat(filepath.Join(svcDir, "etcd-3.5.14.qcow2")); err != nil {
		t.Errorf("sibling etcd-3.5.14.qcow2 must be preserved: %v", err)
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "keep.iso")); err != nil {
		t.Errorf("keep.iso must be preserved: %v", err)
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "junk.txt")); !os.IsNotExist(err) {
		t.Errorf("junk.txt should have been swept, stat err = %v", err)
	}
}

func TestCleanAll_RemovesSynthesizedServiceArtifactsWithSingleBanner(t *testing.T) {
	dir := t.TempDir()
	svcDir := filepath.Join(dir, "output", "services", "ubuntu-26.04")
	mustMkdirAll(t, svcDir)
	for _, name := range []string{
		"vault-2.2.0.qcow2",
		"vault-2.2.0.qcow2.sha256",
		"etcd-3.5.14.qcow2",
		"etcd-3.5.14.qcow2.sha256",
		"keep.qcow2",
	} {
		mustWriteFile(t, filepath.Join(svcDir, name), name)
	}

	cacheDir := t.TempDir()
	mustWriteFile(t, filepath.Join(cacheDir, "junk.txt"), "junk")

	var buf bytes.Buffer
	out := ui.New(&buf, &buf)
	targets := []string{"services/ubuntu-26.04/vault-2.2.0", "services/ubuntu-26.04/etcd-3.5.14"}
	if err := Clean(dir, "all", targets, cacheDir, out); err != nil {
		t.Fatalf("Clean(all, synthesized): %v", err)
	}

	for _, removed := range []string{
		"vault-2.2.0.qcow2",
		"vault-2.2.0.qcow2.sha256",
		"etcd-3.5.14.qcow2",
		"etcd-3.5.14.qcow2.sha256",
	} {
		if _, err := os.Stat(filepath.Join(svcDir, removed)); !os.IsNotExist(err) {
			t.Errorf("%s should have been removed, stat err = %v", removed, err)
		}
	}
	if _, err := os.Stat(filepath.Join(svcDir, "keep.qcow2")); err != nil {
		t.Errorf("unlisted sibling keep.qcow2 must be preserved: %v", err)
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "junk.txt")); !os.IsNotExist(err) {
		t.Errorf("junk.txt should have been swept, stat err = %v", err)
	}
	if got := strings.Count(buf.String(), "Cleaning Packer artifacts..."); got != 1 {
		t.Errorf("start banner count = %d, want 1", got)
	}
	if got := strings.Count(buf.String(), "Packer artifact cleanup completed."); got != 1 {
		t.Errorf("completion banner count = %d, want 1", got)
	}
}

func TestCleanCacheSweep_PreservesISORemovesOtherEntries(t *testing.T) {
	dir := t.TempDir()
	cacheDir := t.TempDir()
	mustWriteFile(t, filepath.Join(cacheDir, "keep.iso"), "iso-content")
	mustWriteFile(t, filepath.Join(cacheDir, "junk.txt"), "junk")
	mustMkdirAll(t, filepath.Join(cacheDir, "stale-build"))

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "never-built", nil, cacheDir, out); err != nil {
		t.Fatalf("Clean with cache sweep: %v", err)
	}

	if _, err := os.Stat(filepath.Join(cacheDir, "keep.iso")); err != nil {
		t.Error(".iso entry must never be targeted by the cache sweep")
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "junk.txt")); !os.IsNotExist(err) {
		t.Errorf("junk.txt still present after sweep, stat err = %v", err)
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "stale-build")); !os.IsNotExist(err) {
		t.Errorf("stale-build still present after sweep, stat err = %v", err)
	}
}

func TestCleanCacheSweep_FallsBackToSudoWhenRemoveAllFails(t *testing.T) {
	dir := t.TempDir()
	cacheDir := t.TempDir()
	unremovableDir := filepath.Join(cacheDir, "locked")
	mustMkdirAll(t, unremovableDir)
	mustWriteFile(t, filepath.Join(unremovableDir, "inside"), "x")
	if err := os.Chmod(cacheDir, 0o500); err != nil {
		t.Fatalf("chmod cacheDir read-only: %v", err)
	}
	t.Cleanup(func() { _ = os.Chmod(cacheDir, 0o700) })

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "never-built", nil, cacheDir, out); err != nil {
		t.Fatalf("Clean with unremovable cache entry: %v", err)
	}
}

func TestClean_SucceedsWithNonexistentCacheDir(t *testing.T) {
	dir := t.TempDir()
	missingCacheDir := filepath.Join(t.TempDir(), "does-not-exist")

	out := ui.New(discard{}, discard{})
	if err := Clean(dir, "never-built", nil, missingCacheDir, out); err != nil {
		t.Errorf("Clean with nonexistent cacheDir = %v, want nil (sweep silently skipped)", err)
	}
}

func TestBuildFromSpec_PropagatesMissingFile(t *testing.T) {
	out := ui.New(discard{}, discard{})
	err := BuildFromSpec(t.Context(), t.TempDir(), filepath.Join(t.TempDir(), "missing.yaml"), nil, out)
	if !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("BuildFromSpec(missing) = %v, want os.ErrNotExist", err)
	}
	if err := BuildSpec(t.Context(), t.TempDir(), packerfactory.ImageSpec{}, nil, out); !errors.Is(err, ErrInvalidImageSpec) {
		t.Fatalf("BuildSpec(empty) = %v, want ErrInvalidImageSpec", err)
	}
	if err := Clean(t.TempDir(), "../bad", nil, "", out); err == nil {
		t.Fatal("Clean(../bad) = nil, want error")
	}

	artDir := t.TempDir()
	svcOut := filepath.Join(artDir, "output", "services", "ubuntu-26.04")
	mustMkdirAll(t, svcOut)
	mustWriteFile(t, filepath.Join(svcOut, "etcd.qcow2"), "x")
	mustWriteFile(t, filepath.Join(svcOut, "vault.qcow2"), "y")
	if err := CleanArtifact(artDir, "services/ubuntu-26.04", "etcd.qcow2", "", out); err != nil {
		t.Fatalf("CleanArtifact: %v", err)
	}
	if _, err := os.Stat(filepath.Join(svcOut, "etcd.qcow2")); !os.IsNotExist(err) {
		t.Error("etcd.qcow2 should have been removed")
	}
	if _, err := os.Stat(filepath.Join(svcOut, "vault.qcow2")); err != nil {
		t.Errorf("sibling vault.qcow2 must be preserved: %v", err)
	}
}

type discard struct{}

func (discard) Write(p []byte) (int, error) { return len(p), nil }

func mustMkdirAll(t *testing.T, path string) {
	t.Helper()
	if err := os.MkdirAll(path, 0o755); err != nil {
		t.Fatalf("mkdir %s: %v", path, err)
	}
}

func mustWriteFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatalf("write %s: %v", path, err)
	}
}
