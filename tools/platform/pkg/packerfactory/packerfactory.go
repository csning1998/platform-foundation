// Package packerfactory provides the embeddable Packer image build factory,
// YAML image specification parser, and Vault guest-credential helper for platform
// and downstream consumer repositories.
package packerfactory

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"strings"
)

// Level identifies the severity or category of a log message emitted by packerfactory.
type Level int

const (
	// LevelStep marks a major phase header.
	LevelStep Level = iota
	// LevelTask marks an individual sub-step.
	LevelTask
	// LevelInfo marks informational output.
	LevelInfo
	// LevelWarn marks a non-fatal warning.
	LevelWarn
	// LevelOK marks successful completion.
	LevelOK
)

// Logger receives structured status updates from packerfactory operations.
type Logger interface {
	Print(level Level, msg string)
	PrintDivider(char string)
}

func emit(log Logger, level Level, msg string) {
	if log != nil {
		log.Print(level, msg)
	}
}

func emitDivider(log Logger, char string) {
	if log != nil {
		log.PrintDivider(char)
	}
}

const (
	sha256Suffix         = ".sha256"
	msgCleaningArtifacts = "Cleaning Packer artifacts..."
	msgCleanupCompleted  = "Packer artifact cleanup completed."
)

func resolveBuildDirs(outputBaseDir string, spec ImageSpec) (relBuildDir, finalDir string, staged bool) {
	if spec.OutputSubdir == "" {
		return spec.Name, filepath.Join(outputBaseDir, spec.Name), false
	}
	finalDir = filepath.Join(outputBaseDir, filepath.FromSlash(spec.OutputSubdir))
	if spec.VMName == "" {
		return spec.OutputSubdir, finalDir, false
	}
	// Hash spec.Name to a fixed 8-hex suffix so QEMU QMP UNIX sockets stay under Linux UNIX_PATH_MAX (108 bytes).
	sum := sha256.Sum256([]byte(spec.Name))
	return path.Join(spec.OutputSubdir, fmt.Sprintf(".build-%x", sum[:4])), finalDir, true
}

func moveStagedArtifacts(stagingDir, finalDir, vmName string) error {
	for _, name := range []string{vmName, vmName + sha256Suffix} {
		src := filepath.Join(stagingDir, name)
		if _, err := os.Stat(src); os.IsNotExist(err) {
			continue
		}
		if err := os.Rename(src, filepath.Join(finalDir, name)); err != nil {
			return fmt.Errorf("packerfactory: move %s to %s: %w", name, finalDir, err)
		}
	}
	return nil
}

// BuildSpec materializes embedded templates into a temporary directory, executes Packer for spec, and cleans up.
func BuildSpec(ctx context.Context, projectRoot string, spec ImageSpec, env []string, log Logger) error {
	if err := validateImageSpec(spec); err != nil {
		return err
	}
	absRoot, err := filepath.Abs(projectRoot)
	if err != nil {
		return fmt.Errorf("packerfactory: resolve project root %s: %w", projectRoot, err)
	}
	emit(log, LevelStep, fmt.Sprintf("Starting new Packer build for [%s] from spec [%s]...", spec.Name, spec.Stage))

	tmpDir, err := os.MkdirTemp("", "platform-packer-*")
	if err != nil {
		return fmt.Errorf("packerfactory: create temporary template dir: %w", err)
	}
	defer func() { _ = os.RemoveAll(tmpDir) }()

	if err := MaterializeTemplates(spec, tmpDir); err != nil {
		return err
	}

	outputBaseDir := filepath.Join(absRoot, "packer", "output")
	if err := os.MkdirAll(outputBaseDir, 0o755); err != nil {
		return fmt.Errorf("packerfactory: create output dir %s: %w", outputBaseDir, err)
	}
	relBuildDir, finalDir, staged := resolveBuildDirs(outputBaseDir, spec)
	buildDir := filepath.Join(outputBaseDir, filepath.FromSlash(relBuildDir))
	if err := os.MkdirAll(filepath.Dir(buildDir), 0o755); err != nil {
		return fmt.Errorf("packerfactory: create output parent dir %s: %w", filepath.Dir(buildDir), err)
	}
	if staged {
		_ = os.RemoveAll(buildDir)
		defer func() { _ = os.RemoveAll(buildDir) }()
	}
	varFile := filepath.Join(tmpDir, "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, absRoot, relBuildDir, varFile); err != nil {
		return err
	}

	for _, args := range [][]string{{"init", tmpDir}, {"build", "-var-file=" + varFile, tmpDir}} {
		cmd := exec.CommandContext(ctx, "packer", args...)
		cmd.Dir, cmd.Env = outputBaseDir, env
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil {
			return fmt.Errorf("packerfactory: packer %s: %w", args[0], err)
		}
	}

	if err := generateQcow2Checksum(buildDir, spec.VMName, log); err != nil {
		return err
	}
	if staged {
		if err := moveStagedArtifacts(buildDir, finalDir, spec.VMName); err != nil {
			return err
		}
	}

	emit(log, LevelOK, fmt.Sprintf("Packer build complete. New image for [%s] is ready.", spec.Name))
	emitDivider(log, "")
	return nil
}

// BuildFromSpec loads specPath and builds the image via BuildSpec.
func BuildFromSpec(ctx context.Context, projectRoot, specPath string, env []string, log Logger) error {
	spec, err := LoadImageSpec(specPath)
	if err != nil {
		return err
	}
	return BuildSpec(ctx, projectRoot, spec, env, log)
}

func finishClean(cacheDir string, log Logger) {
	sweepHostCache(cacheDir, log)
	emit(log, LevelOK, msgCleanupCompleted)
	emitDivider(log, "")
}

// Clean removes Packer output directories under outputRoot and sweeps non-ISO entries from cacheDir.
func Clean(outputRoot, target string, allBases []string, cacheDir string, log Logger) error {
	targets := resolveCleanTargets(target, allBases, log)
	for _, base := range targets {
		if isUnsafePathSegment(base) {
			return fmt.Errorf("packerfactory: invalid clean target %q", base)
		}
	}
	emit(log, LevelStep, msgCleaningArtifacts)
	for _, base := range targets {
		emit(log, LevelTask, "Cleaning output for layer: "+base)
		if err := os.RemoveAll(filepath.Join(outputRoot, base)); err != nil {
			return fmt.Errorf("packerfactory: remove output for %s: %w", base, err)
		}
	}
	finishClean(cacheDir, log)
	return nil
}

// CleanTarget identifies a relative output subdirectory or a single VM artifact inside it.
type CleanTarget struct {
	Subdir string
	VMName string
}

func removeCleanTarget(outputRoot string, target CleanTarget, log Logger) error {
	if target.VMName != "" {
		emit(log, LevelTask, "Cleaning output artifact: "+path.Join(target.Subdir, target.VMName))
		dir := filepath.Join(outputRoot, filepath.FromSlash(target.Subdir))
		for _, name := range []string{target.VMName, target.VMName + sha256Suffix} {
			if err := os.Remove(filepath.Join(dir, name)); err != nil && !os.IsNotExist(err) {
				return fmt.Errorf("packerfactory: remove artifact %s: %w", name, err)
			}
		}
		return nil
	}
	emit(log, LevelTask, "Cleaning output for layer: "+target.Subdir)
	if err := os.RemoveAll(filepath.Join(outputRoot, filepath.FromSlash(target.Subdir))); err != nil {
		return fmt.Errorf("packerfactory: remove output for %s: %w", target.Subdir, err)
	}
	return nil
}

// CleanTargets validates and removes all targets under outputRoot with a single host-cache sweep.
func CleanTargets(outputRoot string, targets []CleanTarget, cacheDir string, log Logger) error {
	for _, t := range targets {
		if !isSafeRelativeSubdir(t.Subdir) || (t.VMName != "" && isUnsafePathSegment(t.VMName)) {
			return fmt.Errorf("packerfactory: invalid clean target %q/%q", t.Subdir, t.VMName)
		}
	}
	emit(log, LevelStep, msgCleaningArtifacts)
	for _, t := range targets {
		if err := removeCleanTarget(outputRoot, t, log); err != nil {
			return err
		}
	}
	finishClean(cacheDir, log)
	return nil
}

// CleanSubdir removes a validated relative output subdirectory under outputRoot and sweeps non-ISO entries from cacheDir.
func CleanSubdir(outputRoot, relTarget, cacheDir string, log Logger) error {
	return CleanTargets(outputRoot, []CleanTarget{{Subdir: relTarget}}, cacheDir, log)
}

// CleanArtifact removes a single VM image (.qcow2 and .sha256) inside relSubdir, preserving sibling images.
func CleanArtifact(outputRoot, relSubdir, vmName, cacheDir string, log Logger) error {
	if isUnsafePathSegment(vmName) {
		return fmt.Errorf("packerfactory: invalid clean artifact %q/%q", relSubdir, vmName)
	}
	return CleanTargets(outputRoot, []CleanTarget{{Subdir: relSubdir, VMName: vmName}}, cacheDir, log)
}

func resolveCleanTargets(target string, allBases []string, log Logger) []string {
	if target != "all" {
		return []string{target}
	}
	if len(allBases) == 0 {
		emit(log, LevelWarn, "no discovered Packer bases; cannot clean 'all'.")
		return nil
	}
	return allBases
}

func sweepHostCache(cacheDir string, log Logger) {
	entries, err := os.ReadDir(cacheDir)
	if err != nil {
		return
	}
	emit(log, LevelTask, "Cleaning Packer cache on host (preserving ISOs)...")
	for _, entry := range entries {
		if strings.HasSuffix(entry.Name(), ".iso") {
			continue
		}
		removeCacheEntry(filepath.Join(cacheDir, entry.Name()), log)
	}
}

func removeCacheEntry(entryPath string, log Logger) {
	if err := os.RemoveAll(entryPath); err == nil {
		return
	}
	if err := exec.Command("sudo", "-n", "rm", "-rf", entryPath).Run(); err != nil {
		emit(log, LevelWarn, "could not remove cache entry "+entryPath+": "+err.Error())
	}
}

func findQcow2Image(outputDir, targetImage string) string {
	if targetImage != "" {
		if _, err := os.Stat(filepath.Join(outputDir, targetImage)); err == nil {
			return targetImage
		}
		return ""
	}
	entries, err := os.ReadDir(outputDir)
	if err != nil {
		return ""
	}
	for _, entry := range entries {
		if strings.HasSuffix(entry.Name(), ".qcow2") {
			return entry.Name()
		}
	}
	return ""
}

func generateQcow2Checksum(outputDir, targetImage string, log Logger) error {
	image := findQcow2Image(outputDir, targetImage)
	if image == "" {
		return nil
	}

	emit(log, LevelTask, "Generating SHA256 checksum for "+image+"...")
	f, err := os.Open(filepath.Join(outputDir, image))
	if err != nil {
		return fmt.Errorf("packerfactory: open %s: %w", image, err)
	}
	defer func() { _ = f.Close() }()

	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return fmt.Errorf("packerfactory: hash %s: %w", image, err)
	}

	line := fmt.Sprintf("%s  %s\n", hex.EncodeToString(h.Sum(nil)), image)
	sumPath := filepath.Join(outputDir, image+sha256Suffix)
	if err := os.WriteFile(sumPath, []byte(line), 0o600); err != nil {
		return fmt.Errorf("packerfactory: write %s: %w", sumPath, err)
	}
	emit(log, LevelInfo, "Checksum generated at "+sumPath)
	return nil
}
