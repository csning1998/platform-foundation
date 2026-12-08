package main

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/operatorops"
)

func TestRunLayerTerraform_PropagatesPrepareError(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	a, _ := newOperationsApp(t, "")
	err := a.runLayerTerraform(context.Background(), []string{"plan"})
	if !errors.Is(err, exec.ErrNotFound) {
		t.Fatalf("runLayerTerraform error = %v, want exec.ErrNotFound", err)
	}
}

func TestRunLayerTerraform_ReportsExecFailure(t *testing.T) {
	workDir := t.TempDir()
	t.Chdir(workDir)

	binDir := t.TempDir()
	fakeTerraform := filepath.Join(binDir, "terraform")
	if err := os.WriteFile(fakeTerraform, []byte("#!/nonexistent/interpreter\n"), 0o700); err != nil {
		t.Fatalf("write fake terraform: %v", err)
	}
	t.Setenv("PATH", binDir)

	a, _ := newOperationsApp(t, "")
	err := a.runLayerTerraform(context.Background(), []string{"plan"})
	if err == nil || !strings.Contains(err.Error(), "terraform: exec") {
		t.Fatalf("runLayerTerraform error = %v, want error containing %q", err, "terraform: exec")
	}
}

func TestRunLayerTerraform_RejectsInvalidOwnerUserBeforePrepare(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	a, _ := newOperationsApp(t, "")
	a.resolveOwnerCode = func() (string, error) {
		return operatorops.ResolveOwnerFromUser("gitlab_runner")
	}
	err := a.runLayerTerraform(context.Background(), []string{"plan"})
	if !errors.Is(err, operatorops.ErrInvalidOwnerUser) {
		t.Fatalf("runLayerTerraform error = %v, want ErrInvalidOwnerUser", err)
	}
}
