package packerops

import (
	"context"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"strings"

	"gopkg.in/yaml.v3"

	"platform/internal/ui"
)

//go:embed templates/distro/* templates/services/* templates/http/*
var embeddedTemplates embed.FS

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
	Distro      string `yaml:"distro" json:"distro"`
	Version     string `yaml:"version" json:"version"`
	ISOURL      string `yaml:"iso_url,omitempty" json:"iso_url,omitempty"`
	ISOChecksum string `yaml:"iso_checksum,omitempty" json:"iso_checksum,omitempty"`
}

// ImageSpec declares a data-driven Packer image build specification.
type ImageSpec struct {
	Name                string       `yaml:"name" json:"name"`
	Stage               Stage        `yaml:"stage" json:"stage"`
	VNCPort             int          `yaml:"vnc_port" json:"vnc_port"`
	SourceImage         string       `yaml:"source_image,omitempty" json:"source_image,omitempty"`
	SourceImageChecksum string       `yaml:"source_image_checksum,omitempty" json:"source_image_checksum,omitempty"`
	CollectionVersion   string       `yaml:"collection_version,omitempty" json:"collection_version,omitempty"`
	Playbook            string       `yaml:"playbook" json:"playbook"`
	Common              HardwareSpec `yaml:"common_spec" json:"common_spec"`
	OS                  OSSpec       `yaml:"os_spec" json:"os_spec"`
}

// ErrInvalidImageSpec reports an image specification missing required fields or violating value bounds.
var ErrInvalidImageSpec = errors.New("packerops: invalid image specification")

// LoadImageSpec reads and validates a YAML image specification file.
func LoadImageSpec(specPath string) (ImageSpec, error) {
	raw, err := os.ReadFile(specPath)
	if err != nil {
		return ImageSpec{}, fmt.Errorf("packerops: read image spec %s: %w", specPath, err)
	}
	var spec ImageSpec
	if err := yaml.Unmarshal(raw, &spec); err != nil {
		return ImageSpec{}, fmt.Errorf("%w: parse %s: %w", ErrInvalidImageSpec, specPath, err)
	}
	if err := validateImageSpec(spec); err != nil {
		return ImageSpec{}, err
	}
	return spec, nil
}

func validateImageSpec(spec ImageSpec) error {
	if spec.Name == "" {
		return fmt.Errorf("%w: name is required", ErrInvalidImageSpec)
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
	if spec.OS.Distro == "" || spec.OS.Version == "" {
		return fmt.Errorf("%w: os_spec distro and version are required", ErrInvalidImageSpec)
	}
	if spec.Stage == StageDistro && (spec.OS.ISOURL == "" || spec.OS.ISOChecksum == "") {
		return fmt.Errorf("%w: distro stage requires os_spec.iso_url and os_spec.iso_checksum", ErrInvalidImageSpec)
	}
	if spec.Stage == StageServices && spec.SourceImage == "" {
		return fmt.Errorf("%w: services stage requires source_image", ErrInvalidImageSpec)
	}
	return nil
}

// MaterializeTemplates writes the embedded Packer templates for stage into targetDir.
func MaterializeTemplates(stage Stage, targetDir string) error {
	if stage != StageDistro && stage != StageServices {
		return fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, stage)
	}
	if err := copyEmbeddedDir(path.Join("templates", string(stage)), targetDir); err != nil {
		return err
	}
	return copyEmbeddedDir("templates/http", filepath.Join(targetDir, "http"))
}

func copyEmbeddedDir(embedDir, destDir string) error {
	if err := os.MkdirAll(destDir, 0o700); err != nil {
		return fmt.Errorf("packerops: create template dir %s: %w", destDir, err)
	}
	entries, err := fs.ReadDir(embeddedTemplates, embedDir)
	if err != nil {
		return fmt.Errorf("packerops: read embedded dir %s: %w", embedDir, err)
	}
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		data, err := embeddedTemplates.ReadFile(path.Join(embedDir, entry.Name()))
		if err != nil {
			return fmt.Errorf("packerops: read embedded %s: %w", entry.Name(), err)
		}
		if err := os.WriteFile(filepath.Join(destDir, entry.Name()), data, 0o600); err != nil {
			return fmt.Errorf("packerops: write template %s: %w", entry.Name(), err)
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

// RenderSpecVarFile writes spec and resolved paths into varFilePath as Packer auto-vars JSON.
func RenderSpecVarFile(spec ImageSpec, projectRoot, outputDir, varFilePath string) error {
	ansibleDir := filepath.Join(projectRoot, "ansible")
	vars := map[string]any{
		"build_name":       spec.Name,
		"vnc_port":         spec.VNCPort,
		"output_directory": outputDir,
		"playbook_file":    resolveSpecPath(projectRoot, spec.Playbook),
		"ansible_dir":      ansibleDir,
		"ansible_config":   filepath.Join(ansibleDir, "ansible.cfg"),
		"common_spec":      spec.Common,
		"os_spec":          spec.OS,
	}
	if spec.Stage == StageServices {
		vars["source_image"] = resolveSpecPath(filepath.Join(projectRoot, "packer", "services"), spec.SourceImage)
		if spec.SourceImageChecksum != "" {
			vars["source_image_checksum"] = spec.SourceImageChecksum
		}
	}
	encoded, err := json.MarshalIndent(vars, "", "  ")
	if err != nil {
		return fmt.Errorf("packerops: encode Packer variables: %w", err)
	}
	if err := os.WriteFile(varFilePath, append(encoded, '\n'), 0o600); err != nil {
		return fmt.Errorf("packerops: write var file %s: %w", varFilePath, err)
	}
	return nil
}

// BuildFromSpec materializes embedded templates into a temporary directory, executes Packer for specPath, and cleans up.
func BuildFromSpec(ctx context.Context, projectRoot, specPath string, env []string, out *ui.Printer) error {
	spec, err := LoadImageSpec(specPath)
	if err != nil {
		return err
	}

	out.Print(ui.Step, fmt.Sprintf("Starting new Packer build for [%s] from spec [%s]...", spec.Name, spec.Stage))

	tmpDir, err := os.MkdirTemp("", "platform-packer-*")
	if err != nil {
		return fmt.Errorf("packerops: create temporary template dir: %w", err)
	}
	defer func() { _ = os.RemoveAll(tmpDir) }()

	if err := MaterializeTemplates(spec.Stage, tmpDir); err != nil {
		return err
	}

	outputDir := filepath.Join(projectRoot, "packer", "output", spec.Name)
	varFile := filepath.Join(tmpDir, "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, projectRoot, outputDir, varFile); err != nil {
		return err
	}

	for _, args := range [][]string{{"init", "."}, {"build", "."}} {
		cmd := exec.CommandContext(ctx, "packer", args...)
		cmd.Dir, cmd.Env = tmpDir, env
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil {
			return fmt.Errorf("packerops: packer %s: %w", strings.Join(args, " "), err)
		}
	}

	if err := generateQcow2Checksum(outputDir, out); err != nil {
		return err
	}

	out.Print(ui.OK, fmt.Sprintf("Packer build complete. New image for [%s] is ready.", spec.Name))
	out.PrintDivider("")
	return nil
}
