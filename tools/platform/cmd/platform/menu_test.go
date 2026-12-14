package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
)

func TestPrintEnvironmentBanner_ToleratesUnreadableEnvFile(t *testing.T) {
	dir := t.TempDir()
	// config.Load(path) errors when path is a directory, exercising the guarded branch that
	// used to dereference a nil *config.Env before printEnvironmentBanner checked the error.
	if err := os.MkdirAll(filepath.Join(dir, ".env"), 0o700); err != nil {
		t.Fatalf("mkdir .env: %v", err)
	}

	var out bytes.Buffer
	a := &app{root: dir, out: ui.New(&out, io.Discard)}

	a.printEnvironmentBanner()

	if !strings.Contains(out.String(), "Environment: "+strings.ToUpper("native")) {
		t.Errorf("output = %q, want it to fall back to the native strategy default", out.String())
	}
}

func TestPrintEnvironmentBanner_DefaultsToNativeOnMissingEnvFile(t *testing.T) {
	dir := t.TempDir() // no .env written; config.Load tolerates a missing file with err == nil

	var out bytes.Buffer
	a := &app{root: dir, out: ui.New(&out, io.Discard)}

	a.printEnvironmentBanner()

	if !strings.Contains(out.String(), "Environment: NATIVE") {
		t.Errorf("output = %q, want it to default to NATIVE when .env does not exist", out.String())
	}
	if strings.Contains(out.String(), "PODMAN") {
		t.Errorf("output = %q, want no Engine line for the native default", out.String())
	}
}

func TestPrintEnvironmentBanner_PrintsPodmanEngineForContainerStrategy(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, ".env"), []byte(`ENVIRONMENT_STRATEGY="container"`+"\n"), 0o600); err != nil {
		t.Fatalf("write .env: %v", err)
	}

	var out bytes.Buffer
	a := &app{root: dir, out: ui.New(&out, io.Discard)}

	a.printEnvironmentBanner()

	if !strings.Contains(out.String(), "Environment: CONTAINER") {
		t.Errorf("output = %q, want Environment: CONTAINER", out.String())
	}
	if !strings.Contains(out.String(), "Engine: PODMAN") {
		t.Errorf("output = %q, want the PODMAN engine line for container strategy", out.String())
	}
}

// Validates printVaultStatusBanner execution when the tenants layer has no outputs and a.env is uninitialized (nil).
// Execution MUST NOT panic or block when evaluating Vault configuration status.
func TestPrintVaultStatusBanner_ToleratesNilEnvWithoutTenantOutputs(t *testing.T) {
	dir := t.TempDir()
	terraform := filepath.Join(dir, "terraform")

	a := &app{root: dir, terraform: terraform, env: nil, out: ui.New(io.Discard, io.Discard)}

	done := make(chan struct{})
	go func() {
		defer close(done)
		a.printVaultStatusBanner(context.Background())
	}()

	select {
	case <-done:
	case <-time.After(10 * time.Second):
		t.Fatal("printVaultStatusBanner did not return within bound (nil a.env must not hang or panic)")
	}
}

func TestResolveCategoryBases_ListsEmbeddedSpecs(t *testing.T) {
	a := &app{}

	distro, err := a.resolveCategoryBases("distro")
	if err != nil {
		t.Fatalf("resolveCategoryBases(distro): %v", err)
	}
	if len(distro) == 0 {
		t.Error("resolveCategoryBases(distro) returned empty, want at least 1 base")
	}

	services, err := a.resolveCategoryBases("services")
	if err != nil {
		t.Fatalf("resolveCategoryBases(services): %v", err)
	}
	if len(services) < 11 {
		t.Errorf("resolveCategoryBases(services) returned %d bases, want at least 11", len(services))
	}
}

func TestBuildCategoryPackerImages_PropagatesEnvErrorAndInvokesPacker(t *testing.T) {
	t.Setenv("VAULT_ADDR", "")
	a, _ := newOperationsApp(t, "")
	if err := a.buildCategoryPackerImages(context.Background(), "distro", []string{"distro/ubuntu/ubuntu-24.04"}); !errors.Is(err, errVaultProxyEnvironmentMissing) {
		t.Fatalf("buildCategoryPackerImages without VAULT_ADDR = %v, want errVaultProxyEnvironmentMissing", err)
	}

	t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
	binDir := t.TempDir()
	marker := filepath.Join(binDir, "packer-invoked")
	script := "#!/bin/sh\necho \"$@\" >> \"" + marker + "\"\nexit 0\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	if err := a.buildCategoryPackerImages(context.Background(), "distro", []string{"distro/ubuntu/ubuntu-24.04"}); err != nil {
		t.Fatalf("buildCategoryPackerImages = %v, want nil", err)
	}
	if _, statErr := os.Stat(marker); statErr != nil {
		t.Fatalf("fake packer was not invoked: %v", statErr)
	}

	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte("#!/bin/sh\nexit 1\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := a.buildCategoryPackerImages(context.Background(), "distro", []string{"distro/ubuntu/ubuntu-24.04"}); err == nil {
		t.Fatal("buildCategoryPackerImages with failing packer = nil, want error")
	}
}

func TestPackerBuildAllMenu_PropagatesEnvErrorAndInvokesPacker(t *testing.T) {
	t.Setenv("VAULT_ADDR", "")
	a, _ := newOperationsApp(t, "")
	if err := a.packerBuildAllMenu(context.Background()); !errors.Is(err, errVaultProxyEnvironmentMissing) {
		t.Fatalf("packerBuildAllMenu without VAULT_ADDR = %v, want errVaultProxyEnvironmentMissing", err)
	}

	t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
	binDir := t.TempDir()
	marker := filepath.Join(binDir, "packer-invoked")
	script := "#!/bin/sh\necho \"$@\" >> \"" + marker + "\"\nexit 0\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	if err := a.packerBuildAllMenu(context.Background()); err != nil {
		t.Fatalf("packerBuildAllMenu = %v, want nil", err)
	}
	if _, statErr := os.Stat(marker); statErr != nil {
		t.Fatalf("fake packer was not invoked: %v", statErr)
	}

	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte("#!/bin/sh\nexit 1\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := a.packerBuildAllMenu(context.Background()); err == nil {
		t.Fatal("packerBuildAllMenu with failing packer = nil, want error")
	}
}
