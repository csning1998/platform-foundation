package packerops

import (
	"context"
	"errors"

	"platform/internal/ui"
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
func LoadImageSpec(_ string) (ImageSpec, error) {
	return ImageSpec{}, nil
}

// MaterializeTemplates writes the embedded Packer templates for stage into targetDir.
func MaterializeTemplates(_ Stage, _ string) error {
	return nil
}

// RenderSpecVarFile writes spec and resolved paths into varFilePath as Packer auto-vars JSON.
func RenderSpecVarFile(_ ImageSpec, _, _, _ string) error {
	return nil
}

// BuildFromSpec materializes embedded templates into a temporary directory, executes Packer for specPath, and cleans up.
func BuildFromSpec(_ context.Context, _, _ string, _ []string, _ *ui.Printer) error {
	return nil
}
