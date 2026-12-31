package packerfactory

import (
	"errors"
	"fmt"
	"os"
	"strings"

	"gopkg.in/yaml.v3"
)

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

// OSSpec defines operating system metadata and optional ISO or cloud disk image coordinates.
type OSSpec struct {
	Distro         string   `yaml:"distro" json:"distro"`
	Version        string   `yaml:"version" json:"version"`
	PackageManager string   `yaml:"package_manager,omitempty" json:"package_manager,omitempty"`
	DiskImage      bool     `yaml:"disk_image,omitempty" json:"disk_image,omitempty"`
	BootCommand    []string `yaml:"boot_command,omitempty" json:"boot_command,omitempty"`
	ISOURL         string   `yaml:"iso_url,omitempty" json:"iso_url,omitempty"`
	ISOChecksum    string   `yaml:"iso_checksum,omitempty" json:"iso_checksum,omitempty"`
}

// ImageSpec declares a data-driven Packer image build specification.
type ImageSpec struct {
	Name                string            `yaml:"name" json:"name"`
	Stage               Stage             `yaml:"stage" json:"stage"`
	VNCPort             int               `yaml:"vnc_port,omitempty" json:"vnc_port,omitempty"`
	VNCPortMin          int               `yaml:"vnc_port_min,omitempty" json:"vnc_port_min,omitempty"`
	VNCPortMax          int               `yaml:"vnc_port_max,omitempty" json:"vnc_port_max,omitempty"`
	OutputSubdir        string            `yaml:"output_subdir,omitempty" json:"output_subdir,omitempty"`
	VMName              string            `yaml:"vm_name,omitempty" json:"vm_name,omitempty"`
	AnsibleGroup        string            `yaml:"ansible_group,omitempty" json:"ansible_group,omitempty"`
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

// ErrInvalidImageSpec reports an image specification missing required fields or violating value bounds.
var ErrInvalidImageSpec = errors.New("packerfactory: invalid image specification")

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

// isSafeRelativeSubdir validates a slash-separated relative subdirectory path without traversal.
func isSafeRelativeSubdir(subdir string) bool {
	if subdir == "" || strings.HasPrefix(subdir, "/") || strings.Contains(subdir, `\`) {
		return false
	}
	for _, seg := range strings.Split(subdir, "/") {
		if isUnsafePathSegment(seg) {
			return false
		}
	}
	return true
}

func validateVNCPort(spec ImageSpec) error {
	if spec.VNCPort == 0 && spec.VNCPortMin > 0 && spec.VNCPortMax >= spec.VNCPortMin {
		if spec.VNCPortMin < 5900 || spec.VNCPortMax > 6000 {
			return fmt.Errorf("%w: vnc_port_min..vnc_port_max %d..%d outside 5900..6000", ErrInvalidImageSpec, spec.VNCPortMin, spec.VNCPortMax)
		}
		return nil
	}
	if spec.VNCPort < 5900 || spec.VNCPort > 6000 {
		return fmt.Errorf("%w: vnc_port %d outside 5900..6000", ErrInvalidImageSpec, spec.VNCPort)
	}
	return nil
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
	if spec.OutputSubdir != "" && !isSafeRelativeSubdir(spec.OutputSubdir) {
		return fmt.Errorf("%w: output_subdir %q must be a safe relative path", ErrInvalidImageSpec, spec.OutputSubdir)
	}
	if spec.VMName != "" && isUnsafePathSegment(spec.VMName) {
		return fmt.Errorf("%w: vm_name %q must be a single path segment", ErrInvalidImageSpec, spec.VMName)
	}
	if spec.Stage != StageDistro && spec.Stage != StageServices {
		return fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, spec.Stage)
	}
	if err := validateVNCPort(spec); err != nil {
		return err
	}
	if spec.Playbook == "" {
		return fmt.Errorf("%w: playbook is required", ErrInvalidImageSpec)
	}
	if spec.Common.CPUs <= 0 || spec.Common.Memory <= 0 || spec.Common.DiskSize <= 0 {
		return fmt.Errorf("%w: common_spec cpus, memory, and disk_size must be positive", ErrInvalidImageSpec)
	}
	return validateOSSpec(spec)
}
