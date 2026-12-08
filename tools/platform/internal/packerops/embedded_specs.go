package packerops

import (
	"context"
	"embed"
	"errors"

	"platform/internal/ui"
	"platform/pkg/packerfactory"
)

//go:embed specs/distro/*.yaml specs/services/*.yaml
var embeddedSpecs embed.FS

// ErrEmbeddedSpecNotFound reports that no embedded image specification exists for the requested name.
var ErrEmbeddedSpecNotFound = errors.New("packerops: embedded image specification not found")

var (
	errNotImplemented = errors.New("packerops: not implemented")
	_                 = embeddedSpecs
)

// LoadEmbeddedSpec reads and validates the named embedded image specification.
func LoadEmbeddedSpec(_ string) (packerfactory.ImageSpec, error) {
	return packerfactory.ImageSpec{}, errNotImplemented
}

// ListEmbeddedSpecs returns sorted embedded image specification names for stage.
func ListEmbeddedSpecs(_ packerfactory.Stage) ([]string, error) {
	return nil, errNotImplemented
}

// ListAllEmbeddedBases returns all sorted embedded image specification names across all stages.
func ListAllEmbeddedBases() ([]string, error) {
	return nil, errNotImplemented
}

// EmbeddedBaseExists reports whether an embedded image specification exists for name.
func EmbeddedBaseExists(_ string) bool {
	return false
}

// BuildEmbeddedSpec loads the named embedded specification and executes Packer via packerfactory.
func BuildEmbeddedSpec(_ context.Context, _, _ string, _ []string, _ *ui.Printer) error {
	return errNotImplemented
}
