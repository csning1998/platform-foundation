package main

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"gitlab.com/csning1998-lab/parent-group-governance/tools/governance/pkg/stateaudit"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/terraformops"
)

func TestStateAuditCmd_RegistersFlagsAndSkipsBootstrap(t *testing.T) {
	a := &app{terraform: t.TempDir()}
	cmd := a.stateAuditCmd()
	if cmd.Name() != "state-audit" {
		t.Fatalf("cmd.Name() = %q, want %q", cmd.Name(), "state-audit")
	}
	if isBootstrapRequired(cmd) {
		t.Error("state-audit runs .env bootstrap, want skip-bootstrap")
	}
	for _, flagName := range []string{"history", "reveal"} {
		flag := cmd.Flags().Lookup(flagName)
		if flag == nil || flag.DefValue != "false" {
			t.Errorf("flag %q = %v, want default false", flagName, flag)
		}
	}
	if !cmd.HasAlias("audit-state") {
		t.Error("state-audit missing alias audit-state")
	}
}

func TestResolveStateAuditConfig_RequiresBackendCredentials(t *testing.T) {
	t.Setenv("TF_HTTP_USERNAME", "")
	t.Setenv("TF_HTTP_PASSWORD", "")

	a := &app{terraform: t.TempDir()}
	_, err := a.resolveStateAuditConfig(false)
	if !errors.Is(err, stateaudit.ErrCredentialsMissing) {
		t.Fatalf("resolveStateAuditConfig error = %v, want ErrCredentialsMissing", err)
	}
}

func TestResolveStateAuditConfig_BuildsConfigForLayersDir(t *testing.T) {
	tfDir := t.TempDir()
	for _, name := range []string{"administration-sample", "sample-layer"} {
		layerDir := filepath.Join(tfDir, "layers", name)
		if err := os.MkdirAll(layerDir, 0o755); err != nil {
			t.Fatalf("mkdir layer: %v", err)
		}
		backendTF := "terraform {\n  backend \"http\" {}\n}\n"
		if err := os.WriteFile(filepath.Join(layerDir, "providers.tf"), []byte(backendTF), 0o600); err != nil {
			t.Fatalf("write providers.tf: %v", err)
		}
	}

	t.Setenv("TF_HTTP_USERNAME", "example-user")
	t.Setenv("TF_HTTP_PASSWORD", "example-pass")
	t.Setenv(terraformops.StateBaseEnvKey, "https://gitlab.example.internal/api/v4/projects/7/terraform/state")

	a := &app{terraform: tfDir}
	cfg, err := a.resolveStateAuditConfig(true)
	if err != nil {
		t.Fatalf("resolveStateAuditConfig: %v", err)
	}
	if !cfg.History {
		t.Error("cfg.History = false, want true")
	}
	if len(cfg.Layers) != 2 ||
		cfg.Layers[0].Name != "administration-sample" ||
		cfg.Layers[0].Address != "https://gitlab.example.internal/api/v4/projects/7/terraform/state/administration-sample" ||
		cfg.Layers[1].Name != "sample-layer" {
		t.Fatalf("cfg.Layers = %+v, want administration-sample and sample-layer with derived addresses", cfg.Layers)
	}
}

func TestBuildMainMenuOptions_IncludesStateAudit(t *testing.T) {
	a := &app{}
	for _, opt := range a.buildMainMenuOptions() {
		if opt.label == stateAuditMenuLabel {
			return
		}
	}
	t.Fatalf("main menu options missing %q", stateAuditMenuLabel)
}

func TestRepositoryStateAuditIgnoreFile_ParsesStrictly(t *testing.T) {
	cwd, err := os.Getwd()
	if err != nil {
		t.Fatalf("Getwd: %v", err)
	}
	root, err := resolveProjectRoot(cwd)
	if err != nil {
		t.Fatalf("resolveProjectRoot: %v", err)
	}
	ignores, err := stateaudit.LoadIgnores(filepath.Join(root, "terraform", stateaudit.IgnoreFileName))
	if err != nil {
		t.Fatalf("LoadIgnores: %v", err)
	}
	if len(ignores) == 0 {
		t.Fatal("LoadIgnores returned empty slice, want non-empty public ignore entries")
	}
}
