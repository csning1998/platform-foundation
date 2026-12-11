// Package packerfactory provides the embeddable Packer image build factory,
// YAML image specification parser, and Vault guest-credential helper for platform
// and downstream consumer repositories.
package packerfactory

import (
	"bytes"
	"context"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"text/template"

	vaultapi "github.com/hashicorp/vault/api"
	"gopkg.in/yaml.v3"
)

//go:embed templates/*.tmpl templates/http/*
var embeddedTemplates embed.FS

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

// Stage identifies which Packer build pipeline stage an image specification targets.
type Stage string

const (
	// StageDistro builds an OS base image from an installation ISO.
	StageDistro Stage = "distro"
	// StageServices builds a service image layered on top of a distro qcow2 backing image.
	StageServices Stage = "services"
)

// HardwareSpec defines the QEMU virtual hardware allocation for an image build.
type HardwareSpec struct {
	CPUs     int `yaml:"cpus" json:"cpus"`
	Memory   int `yaml:"memory" json:"memory"`
	DiskSize int `yaml:"disk_size" json:"disk_size"`
}

// OSSpec defines operating system metadata and optional ISO installation coordinates.
type OSSpec struct {
	Distro         string   `yaml:"distro" json:"distro"`
	Version        string   `yaml:"version" json:"version"`
	PackageManager string   `yaml:"package_manager,omitempty" json:"package_manager,omitempty"`
	BootCommand    []string `yaml:"boot_command,omitempty" json:"boot_command,omitempty"`
	ISOURL         string   `yaml:"iso_url,omitempty" json:"iso_url,omitempty"`
	ISOChecksum    string   `yaml:"iso_checksum,omitempty" json:"iso_checksum,omitempty"`
}

// ImageSpec declares a data-driven Packer image build specification.
type ImageSpec struct {
	Name                string            `yaml:"name" json:"name"`
	Stage               Stage             `yaml:"stage" json:"stage"`
	VNCPort             int               `yaml:"vnc_port" json:"vnc_port"`
	SourceImage         string            `yaml:"source_image,omitempty" json:"source_image,omitempty"`
	SourceImageChecksum string            `yaml:"source_image_checksum,omitempty" json:"source_image_checksum,omitempty"`
	CollectionVersion   string            `yaml:"collection_version,omitempty" json:"collection_version,omitempty"`
	Playbook            string            `yaml:"playbook" json:"playbook"`
	AnsibleDir          string            `yaml:"ansible_dir,omitempty" json:"ansible_dir,omitempty"`
	AnsibleConfig       string            `yaml:"ansible_config,omitempty" json:"ansible_config,omitempty"`
	ExtraVars           map[string]string `yaml:"extra_vars,omitempty" json:"extra_vars,omitempty"`
	Common              HardwareSpec      `yaml:"common_spec" json:"common_spec"`
	OS                  OSSpec            `yaml:"os_spec" json:"os_spec"`
}

var (
	// ErrInvalidImageSpec reports an image specification missing required fields or violating value bounds.
	ErrInvalidImageSpec = errors.New("packerfactory: invalid image specification")
	// ErrGuestCredentialMissing reports a Vault guest-image secret missing one of the required SSH fields.
	ErrGuestCredentialMissing = errors.New("packerfactory: the guest VM credentials lack a field")

	guestCredentialFields = []string{"ssh_username", "ssh_password", "ssh_password_hash", "ssh_public_key_path"}
)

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

// LoadImageSpecBytes parses and validates a YAML image specification from raw bytes.
func LoadImageSpecBytes(raw []byte, source string) (ImageSpec, error) {
	var spec ImageSpec
	if err := yaml.Unmarshal(raw, &spec); err != nil {
		return ImageSpec{}, fmt.Errorf("%w: parse %s: %w", ErrInvalidImageSpec, source, err)
	}
	if err := validateImageSpec(spec); err != nil {
		return ImageSpec{}, err
	}
	return spec, nil
}

// LoadImageSpec reads and validates a YAML image specification file.
func LoadImageSpec(specPath string) (ImageSpec, error) {
	raw, err := os.ReadFile(specPath)
	if err != nil {
		return ImageSpec{}, fmt.Errorf("packerfactory: read image spec %s: %w", specPath, err)
	}
	return LoadImageSpecBytes(raw, specPath)
}

func isUnsafePathSegment(name string) bool {
	return name == "" || name == "." || name == ".." || strings.ContainsAny(name, `/\`)
}

func validateOSSpec(spec ImageSpec) error {
	if isUnsafePathSegment(spec.OS.Distro) || isUnsafePathSegment(spec.OS.Version) {
		return fmt.Errorf("%w: os_spec distro and version must be non-empty single path segments", ErrInvalidImageSpec)
	}
	if _, _, err := resolveDistroProfile(spec.OS); err != nil {
		return err
	}
	if spec.Stage == StageDistro && (spec.OS.ISOURL == "" || spec.OS.ISOChecksum == "") {
		return fmt.Errorf("%w: distro stage requires os_spec.iso_url and os_spec.iso_checksum", ErrInvalidImageSpec)
	}
	if spec.Stage == StageServices && spec.SourceImage == "" {
		return fmt.Errorf("%w: services stage requires source_image", ErrInvalidImageSpec)
	}
	return nil
}

func validateImageSpec(spec ImageSpec) error {
	if isUnsafePathSegment(spec.Name) {
		return fmt.Errorf("%w: name %q must be a non-empty single path segment", ErrInvalidImageSpec, spec.Name)
	}
	if spec.Stage != StageDistro && spec.Stage != StageServices {
		return fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, spec.Stage)
	}
	if spec.VNCPort < 5900 || spec.VNCPort > 6000 {
		return fmt.Errorf("%w: vnc_port %d outside 5900..6000", ErrInvalidImageSpec, spec.VNCPort)
	}
	if spec.Playbook == "" {
		return fmt.Errorf("%w: playbook is required", ErrInvalidImageSpec)
	}
	if spec.Common.CPUs <= 0 || spec.Common.Memory <= 0 || spec.Common.DiskSize <= 0 {
		return fmt.Errorf("%w: common_spec cpus, memory, and disk_size must be positive", ErrInvalidImageSpec)
	}
	return validateOSSpec(spec)
}

type templateContext struct {
	ImageSpec
	UsesAutoinstall   bool
	BootCommand       []string
	DistroShellInline []string
}

func buildTemplateContext(spec ImageSpec) (templateContext, error) {
	if spec.Stage != StageDistro && spec.Stage != StageServices {
		return templateContext{}, fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, spec.Stage)
	}
	profile, inline, err := resolveDistroProfile(spec.OS)
	if err != nil {
		return templateContext{}, err
	}
	ctx := templateContext{
		ImageSpec:       spec,
		UsesAutoinstall: spec.Stage == StageDistro && profile.usesCloudInitAutoinstall,
	}
	if spec.Stage == StageDistro {
		ctx.BootCommand = spec.OS.BootCommand
		if len(ctx.BootCommand) == 0 {
			ctx.BootCommand = profile.bootCommand
		}
		ctx.DistroShellInline = inline
	}
	return ctx, nil
}

func encodeHCLString(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `"`, `\"`)
	s = strings.ReplaceAll(s, `${`, `$${`)
	return `"` + s + `"`
}

// MaterializeTemplates renders the embedded Packer templates for spec into targetDir.
func MaterializeTemplates(spec ImageSpec, targetDir string) error {
	tplCtx, err := buildTemplateContext(spec)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(targetDir, 0o700); err != nil {
		return fmt.Errorf("packerfactory: create template dir %s: %w", targetDir, err)
	}

	funcs := template.FuncMap{"hclString": encodeHCLString}
	for _, name := range []string{"source.pkr.hcl", "build.pkr.hcl", "variables.pkr.hcl"} {
		raw, err := embeddedTemplates.ReadFile(path.Join("templates", name+".tmpl"))
		if err != nil {
			return fmt.Errorf("packerfactory: read embedded template %s: %w", name, err)
		}
		tmpl, err := template.New(name).Funcs(funcs).Delims("<%", "%>").Parse(string(raw))
		if err != nil {
			return fmt.Errorf("packerfactory: parse template %s: %w", name, err)
		}
		var buf bytes.Buffer
		if err := tmpl.Execute(&buf, tplCtx); err != nil {
			return fmt.Errorf("packerfactory: render template %s: %w", name, err)
		}
		if err := os.WriteFile(filepath.Join(targetDir, name), buf.Bytes(), 0o600); err != nil {
			return fmt.Errorf("packerfactory: write rendered %s: %w", name, err)
		}
	}
	return copyEmbeddedDir("templates/http", filepath.Join(targetDir, "http"))
}

func copyEmbeddedDir(embedDir, destDir string) error {
	if err := os.MkdirAll(destDir, 0o700); err != nil {
		return fmt.Errorf("packerfactory: create template dir %s: %w", destDir, err)
	}
	entries, err := fs.ReadDir(embeddedTemplates, embedDir)
	if err != nil {
		return fmt.Errorf("packerfactory: read embedded dir %s: %w", embedDir, err)
	}
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		data, err := embeddedTemplates.ReadFile(path.Join(embedDir, entry.Name()))
		if err != nil {
			return fmt.Errorf("packerfactory: read embedded %s: %w", entry.Name(), err)
		}
		if err := os.WriteFile(filepath.Join(destDir, entry.Name()), data, 0o600); err != nil {
			return fmt.Errorf("packerfactory: write template %s: %w", entry.Name(), err)
		}
	}
	return nil
}

func resolveSpecPath(baseDir, rawPath string) string {
	if filepath.IsAbs(rawPath) {
		return rawPath
	}
	return filepath.Join(baseDir, rawPath)
}

func encodeExtraVarArgs(extraVars map[string]string) []string {
	keys := make([]string, 0, len(extraVars))
	for k := range extraVars {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	args := make([]string, 0, len(keys)*2)
	for _, k := range keys {
		args = append(args, "--extra-vars", k+"="+extraVars[k])
	}
	return args
}

// RenderSpecVarFile writes spec and resolved paths into varFilePath as Packer auto-vars JSON.
func RenderSpecVarFile(spec ImageSpec, projectRoot, outputDir, varFilePath string) error {
	absRoot, err := filepath.Abs(projectRoot)
	if err != nil {
		return fmt.Errorf("packerfactory: resolve project root %s: %w", projectRoot, err)
	}
	ansibleDir := filepath.Join(absRoot, "ansible")
	if spec.AnsibleDir != "" {
		ansibleDir = resolveSpecPath(absRoot, spec.AnsibleDir)
	}
	ansibleConfig := filepath.Join(ansibleDir, "ansible.cfg")
	if spec.AnsibleConfig != "" {
		ansibleConfig = resolveSpecPath(absRoot, spec.AnsibleConfig)
	}
	vars := map[string]any{
		"build_name":       spec.Name,
		"vnc_port":         spec.VNCPort,
		"output_directory": outputDir,
		"playbook_file":    resolveSpecPath(absRoot, spec.Playbook),
		"ansible_dir":      ansibleDir,
		"ansible_config":   ansibleConfig,
		"common_spec":      spec.Common,
		"os_spec":          spec.OS,
	}
	if len(spec.ExtraVars) > 0 {
		vars["extra_vars"] = encodeExtraVarArgs(spec.ExtraVars)
	}
	if spec.Stage == StageServices {
		sourceBase := absRoot
		if strings.HasPrefix(spec.SourceImage, "..") {
			sourceBase = filepath.Join(absRoot, "packer", "services")
		}
		vars["source_image"] = resolveSpecPath(sourceBase, spec.SourceImage)
		if spec.SourceImageChecksum != "" {
			vars["source_image_checksum"] = spec.SourceImageChecksum
		}
	}
	encoded, err := json.MarshalIndent(vars, "", "  ")
	if err != nil {
		return fmt.Errorf("packerfactory: encode Packer variables: %w", err)
	}
	if err := os.WriteFile(varFilePath, append(encoded, '\n'), 0o600); err != nil {
		return fmt.Errorf("packerfactory: write var file %s: %w", varFilePath, err)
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
	outputDir := filepath.Join(outputBaseDir, spec.Name)
	varFile := filepath.Join(tmpDir, "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, absRoot, spec.Name, varFile); err != nil {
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

	if err := generateQcow2Checksum(outputDir, log); err != nil {
		return err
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

// Clean removes Packer output directories under outputRoot and sweeps non-ISO entries from cacheDir.
func Clean(outputRoot, target string, allBases []string, cacheDir string, log Logger) error {
	targets := resolveCleanTargets(target, allBases, log)
	for _, base := range targets {
		if isUnsafePathSegment(base) {
			return fmt.Errorf("packerfactory: invalid clean target %q", base)
		}
	}
	emit(log, LevelStep, "Cleaning Packer artifacts...")
	for _, base := range targets {
		emit(log, LevelTask, "Cleaning output for layer: "+base)
		if err := os.RemoveAll(filepath.Join(outputRoot, base)); err != nil {
			return fmt.Errorf("packerfactory: remove output for %s: %w", base, err)
		}
	}
	sweepHostCache(cacheDir, log)
	emit(log, LevelOK, "Packer artifact cleanup completed.")
	emitDivider(log, "")
	return nil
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

func generateQcow2Checksum(outputDir string, log Logger) error {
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
	sumPath := filepath.Join(outputDir, image+".sha256")
	if err := os.WriteFile(sumPath, []byte(line), 0o600); err != nil {
		return fmt.Errorf("packerfactory: write %s: %w", sumPath, err)
	}
	emit(log, LevelInfo, "Checksum generated at "+sumPath)
	return nil
}

// ReadGuestCredentialEnv reads guest VM SSH credentials from Vault KV v2 at kvPath and returns PKR_VAR_* entries.
func ReadGuestCredentialEnv(ctx context.Context, client *vaultapi.Client, kvPath string) ([]string, error) {
	secret, err := client.KVv2("secret").Get(ctx, kvPath)
	if err != nil {
		return nil, fmt.Errorf("packerfactory: read secret/%s: %w", kvPath, err)
	}
	env := make([]string, 0, len(guestCredentialFields))
	for _, field := range guestCredentialFields {
		value, ok := secret.Data[field].(string)
		if !ok || value == "" {
			return nil, fmt.Errorf("%w: %s", ErrGuestCredentialMissing, field)
		}
		env = append(env, "PKR_VAR_"+field+"="+value)
	}
	return env, nil
}
