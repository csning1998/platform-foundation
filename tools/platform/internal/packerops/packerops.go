package packerops

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"

	vaultapi "github.com/hashicorp/vault/api"

	"platform/internal/config"
	"platform/internal/ui"
	"platform/pkg/packerfactory"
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

func Clean(packerDir, target string, allBases []string, cacheDir string, out *ui.Printer) error {
	return packerfactory.Clean(filepath.Join(packerDir, "output"), target, allBases, cacheDir, uiLogger{out})
}

// BuildFromSpec loads specPath and delegates image building to packerfactory.
func BuildFromSpec(ctx context.Context, projectRoot, specPath string, env []string, out *ui.Printer) error {
	return packerfactory.BuildFromSpec(ctx, projectRoot, specPath, env, uiLogger{out})
}

func resolveBaseCategoryDir(packerDir, base string) string {
	if _, err := os.Stat(filepath.Join(packerDir, "distro", base+".pkrvars.hcl")); err == nil {
		return "distro"
	}
	return "services"
}

func BaseExists(packerDir, base string) bool {
	sub := resolveBaseCategoryDir(packerDir, base)
	_, err := os.Stat(filepath.Join(packerDir, sub, base+".pkrvars.hcl"))
	return err == nil
}

func Build(ctx context.Context, packerDir, base string, env []string, out *ui.Printer) error {
	sub := resolveBaseCategoryDir(packerDir, base)
	varFile := filepath.Join(packerDir, sub, base+".pkrvars.hcl")
	if _, err := os.Stat(varFile); err != nil {
		return fmt.Errorf("packerops: var file not found: %s: %w", varFile, err)
	}

	out.Print(ui.Step, fmt.Sprintf("Starting new Packer build for [%s] in [%s]...", base, sub))

	targetDir := filepath.Join(packerDir, sub)

	initCmd := exec.CommandContext(ctx, "packer", "init", ".")
	initCmd.Dir, initCmd.Env = targetDir, env
	initCmd.Stdout, initCmd.Stderr = os.Stdout, os.Stderr
	if err := initCmd.Run(); err != nil {
		return fmt.Errorf("packerops: packer init: %w", err)
	}

	buildCmd := exec.CommandContext(ctx, "packer", "build",
		"-var-file=../values.pkrvars.hcl",
		"-var-file="+base+".pkrvars.hcl",
		"-var", "build_name="+base,
		".",
	)
	buildCmd.Dir, buildCmd.Env = targetDir, env
	buildCmd.Stdout, buildCmd.Stderr = os.Stdout, os.Stderr
	if err := buildCmd.Run(); err != nil {
		return fmt.Errorf("packerops: packer build: %w", err)
	}

	if err := generateQcow2Checksum(filepath.Join(packerDir, "output", base), out); err != nil {
		return err
	}

	out.Print(ui.OK, fmt.Sprintf("Packer build complete. New image for [%s] is ready.", base))
	out.PrintDivider("")
	return nil
}

func generateQcow2Checksum(outputDir string, out *ui.Printer) error {
	entries, err := os.ReadDir(outputDir)
	if err != nil {
		return nil
	}
	var image string
	for _, entry := range entries {
		if strings.HasSuffix(entry.Name(), ".qcow2") {
			image = entry.Name()
			break
		}
	}
	if image == "" {
		return nil
	}

	out.Print(ui.Task, "Generating SHA256 checksum for "+image+"...")
	f, err := os.Open(filepath.Join(outputDir, image))
	if err != nil {
		return fmt.Errorf("packerops: open %s: %w", image, err)
	}
	defer func() { _ = f.Close() }()

	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return fmt.Errorf("packerops: hash %s: %w", image, err)
	}

	line := fmt.Sprintf("%s  %s\n", hex.EncodeToString(h.Sum(nil)), image)
	sumPath := filepath.Join(outputDir, image+".sha256")
	if err := os.WriteFile(sumPath, []byte(line), 0o644); err != nil {
		return fmt.Errorf("packerops: write %s: %w", sumPath, err)
	}
	out.Print(ui.Info, "Checksum generated at "+sumPath)
	return nil
}

func ListDistroBases(packerDir string) ([]string, error) { return listBases(packerDir, "distro") }

func ListServiceBases(packerDir string) ([]string, error) { return listBases(packerDir, "services") }

func listBases(packerDir, sub string) ([]string, error) {
	entries, err := os.ReadDir(filepath.Join(packerDir, sub))
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("packerops: read %s: %w", filepath.Join(packerDir, sub), err)
	}
	var bases []string
	for _, entry := range entries {
		if strings.HasSuffix(entry.Name(), ".pkrvars.hcl") {
			bases = append(bases, strings.TrimSuffix(entry.Name(), ".pkrvars.hcl"))
		}
	}
	sort.Strings(bases)
	return bases, nil
}
