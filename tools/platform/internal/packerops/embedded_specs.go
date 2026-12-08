package packerops

import (
	"context"
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"path"
	"sort"
	"strings"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

//go:embed specs/distro/*.yaml specs/services/*.yaml
var embeddedSpecs embed.FS

// ErrEmbeddedSpecNotFound reports that no embedded image specification exists for the requested name.
var ErrEmbeddedSpecNotFound = errors.New("packerops: embedded image specification not found")

// LoadEmbeddedSpec reads and validates the named embedded image specification.
func LoadEmbeddedSpec(name string) (packerfactory.ImageSpec, error) {
	if name == "" || strings.ContainsAny(name, "/\\") {
		return packerfactory.ImageSpec{}, fmt.Errorf("%w: %s", ErrEmbeddedSpecNotFound, name)
	}
	for _, stage := range []packerfactory.Stage{packerfactory.StageDistro, packerfactory.StageServices} {
		specPath := path.Join("specs", string(stage), name+".yaml")
		raw, err := embeddedSpecs.ReadFile(specPath)
		if errors.Is(err, fs.ErrNotExist) {
			continue
		}
		if err != nil {
			return packerfactory.ImageSpec{}, fmt.Errorf("packerops: read embedded spec %s: %w", specPath, err)
		}
		return packerfactory.LoadImageSpecBytes(raw, specPath)
	}
	return packerfactory.ImageSpec{}, fmt.Errorf("%w: %s", ErrEmbeddedSpecNotFound, name)
}

// ListEmbeddedSpecs returns sorted embedded image specification names for stage.
func ListEmbeddedSpecs(stage packerfactory.Stage) ([]string, error) {
	if stage != packerfactory.StageDistro && stage != packerfactory.StageServices {
		return nil, fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, stage)
	}
	dir := path.Join("specs", string(stage))
	entries, err := fs.ReadDir(embeddedSpecs, dir)
	if err != nil {
		return nil, fmt.Errorf("packerops: read embedded specs %s: %w", dir, err)
	}
	var names []string
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".yaml") {
			continue
		}
		names = append(names, strings.TrimSuffix(entry.Name(), ".yaml"))
	}
	sort.Strings(names)
	return names, nil
}

// ListAllEmbeddedBases returns all sorted embedded image specification names across all stages.
func ListAllEmbeddedBases() ([]string, error) {
	var all []string
	for _, stage := range []packerfactory.Stage{packerfactory.StageDistro, packerfactory.StageServices} {
		names, err := ListEmbeddedSpecs(stage)
		if err != nil {
			return nil, err
		}
		all = append(all, names...)
	}
	sort.Strings(all)
	return all, nil
}

// EmbeddedBaseExists reports whether an embedded image specification exists for name.
func EmbeddedBaseExists(name string) bool {
	if name == "" || strings.ContainsAny(name, "/\\") {
		return false
	}
	for _, stage := range []packerfactory.Stage{packerfactory.StageDistro, packerfactory.StageServices} {
		if _, err := fs.Stat(embeddedSpecs, path.Join("specs", string(stage), name+".yaml")); err == nil {
			return true
		}
	}
	return false
}

// BuildEmbeddedSpec loads the named embedded specification and executes Packer via packerfactory.
func BuildEmbeddedSpec(ctx context.Context, projectRoot, name string, env []string, out *ui.Printer) error {
	spec, err := LoadEmbeddedSpec(name)
	if err != nil {
		return err
	}
	return packerfactory.BuildSpec(ctx, projectRoot, spec, env, uiLogger{out})
}
