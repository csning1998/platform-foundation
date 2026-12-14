package packerops

import (
	"context"
	"path/filepath"
	"strings"

	vaultapi "github.com/hashicorp/vault/api"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

type uiLogger struct{ p *ui.Printer }

func (l uiLogger) Print(level packerfactory.Level, msg string) {
	switch level {
	case packerfactory.LevelStep:
		l.p.Print(ui.Step, msg)
	case packerfactory.LevelTask:
		l.p.Print(ui.Task, msg)
	case packerfactory.LevelWarn:
		l.p.Print(ui.Warn, msg)
	case packerfactory.LevelOK:
		l.p.Print(ui.OK, msg)
	default:
		l.p.Print(ui.Info, msg)
	}
}

func (l uiLogger) PrintDivider(char string) { l.p.PrintDivider(char) }

var guestCredentialPath = config.ProjectCode + "/packer/guest-image"

var (
	// ErrGuestCredentialMissing reports a Vault guest-image secret missing one of the required SSH fields.
	ErrGuestCredentialMissing = packerfactory.ErrGuestCredentialMissing
	// ErrInvalidImageSpec reports an image specification missing required fields or violating value bounds.
	ErrInvalidImageSpec = packerfactory.ErrInvalidImageSpec
)

// ReadGuestCredentialEnv omits credential values from returned errors, preventing guest SSH secrets from leaking into logs.
func ReadGuestCredentialEnv(ctx context.Context, client *vaultapi.Client) ([]string, error) {
	return packerfactory.ReadGuestCredentialEnv(ctx, client, guestCredentialPath)
}

func resolveCleanEntry(target string) packerfactory.CleanTarget {
	if spec, err := LoadEmbeddedSpec(target); err == nil && spec.OutputSubdir != "" && spec.VMName != "" {
		return packerfactory.CleanTarget{Subdir: spec.OutputSubdir, VMName: spec.VMName}
	}
	return packerfactory.CleanTarget{Subdir: target}
}

func Clean(packerDir, target string, allBases []string, cacheDir string, out *ui.Printer) error {
	outputRoot := filepath.Join(packerDir, "output")
	if target == "all" {
		if len(allBases) == 0 {
			return packerfactory.Clean(outputRoot, target, allBases, cacheDir, uiLogger{out})
		}
		targets := make([]packerfactory.CleanTarget, 0, len(allBases))
		for _, base := range allBases {
			targets = append(targets, resolveCleanEntry(base))
		}
		return packerfactory.CleanTargets(outputRoot, targets, cacheDir, uiLogger{out})
	}
	if strings.Contains(target, "/") {
		entry := resolveCleanEntry(target)
		if entry.VMName != "" {
			return packerfactory.CleanArtifact(outputRoot, entry.Subdir, entry.VMName, cacheDir, uiLogger{out})
		}
		return packerfactory.CleanSubdir(outputRoot, entry.Subdir, cacheDir, uiLogger{out})
	}
	return packerfactory.Clean(outputRoot, target, allBases, cacheDir, uiLogger{out})
}

// CleanArtifact removes a single VM image (.qcow2 and .sha256) inside relSubdir, preserving sibling images.
func CleanArtifact(packerDir, relSubdir, vmName, cacheDir string, out *ui.Printer) error {
	return packerfactory.CleanArtifact(filepath.Join(packerDir, "output"), relSubdir, vmName, cacheDir, uiLogger{out})
}

// BuildFromSpec loads specPath and delegates image building to packerfactory.
func BuildFromSpec(ctx context.Context, projectRoot, specPath string, env []string, out *ui.Printer) error {
	return packerfactory.BuildFromSpec(ctx, projectRoot, specPath, env, uiLogger{out})
}

// BuildSpec delegates image building for a validated spec to packerfactory.
func BuildSpec(ctx context.Context, projectRoot string, spec packerfactory.ImageSpec, env []string, out *ui.Printer) error {
	return packerfactory.BuildSpec(ctx, projectRoot, spec, env, uiLogger{out})
}
