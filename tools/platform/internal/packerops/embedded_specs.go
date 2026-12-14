package packerops

import (
	"context"
	"embed"
	"errors"
	"fmt"
	"sort"
	"strings"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

//go:embed specs
var embeddedSpecs embed.FS

// ErrEmbeddedSpecNotFound reports that no synthesized image specification exists for the requested target.
var ErrEmbeddedSpecNotFound = errors.New("packerops: embedded image specification not found")

func isInvalidTargetQuery(target string) bool {
	return target == "" || strings.HasPrefix(target, "/") || strings.Contains(target, `\`) || strings.Contains(target, "..")
}

// LoadSpecFromRoot resolves target from disk specs under projectRoot (when present) or embedded specs.
func LoadSpecFromRoot(projectRoot, target string) (packerfactory.ImageSpec, error) {
	if isInvalidTargetQuery(target) {
		return packerfactory.ImageSpec{}, fmt.Errorf("%w: %s", ErrEmbeddedSpecNotFound, target)
	}
	cat, err := loadCatalog(projectRoot)
	if err != nil {
		return packerfactory.ImageSpec{}, err
	}
	spec, ok := cat.specs[target]
	if !ok {
		return packerfactory.ImageSpec{}, fmt.Errorf("%w: %s", ErrEmbeddedSpecNotFound, target)
	}
	return spec, nil
}

// LoadEmbeddedSpec reads and validates the named synthesized image specification.
func LoadEmbeddedSpec(name string) (packerfactory.ImageSpec, error) {
	return LoadSpecFromRoot("", name)
}

// ListEmbeddedSpecs returns sorted synthesized image specification target IDs for stage.
func ListEmbeddedSpecs(stage packerfactory.Stage) ([]string, error) {
	if stage != packerfactory.StageDistro && stage != packerfactory.StageServices {
		return nil, fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, stage)
	}
	cat, err := loadCatalog("")
	if err != nil {
		return nil, err
	}
	if stage == packerfactory.StageDistro {
		return cat.distroIDs, nil
	}
	return cat.serviceIDs, nil
}

// ListAllEmbeddedBases returns all sorted synthesized image specification target IDs across all stages.
func ListAllEmbeddedBases() ([]string, error) {
	cat, err := loadCatalog("")
	if err != nil {
		return nil, err
	}
	all := make([]string, 0, len(cat.distroIDs)+len(cat.serviceIDs))
	all = append(all, cat.distroIDs...)
	all = append(all, cat.serviceIDs...)
	sort.Strings(all)
	return all, nil
}

// EmbeddedBaseExists reports whether a synthesized image specification exists for target.
func EmbeddedBaseExists(name string) bool {
	_, err := LoadEmbeddedSpec(name)
	return err == nil
}

// ResolveTargets expands an exact target ID or folder prefix (e.g. "services/ubuntu/26.04") into sorted target IDs.
func ResolveTargets(projectRoot, target string) ([]string, error) {
	if isInvalidTargetQuery(target) {
		return nil, fmt.Errorf("%w: %s", ErrEmbeddedSpecNotFound, target)
	}
	cleanTarget := strings.TrimSuffix(target, "/")
	cat, err := loadCatalog(projectRoot)
	if err != nil {
		return nil, err
	}
	if _, ok := cat.specs[cleanTarget]; ok {
		return []string{cleanTarget}, nil
	}
	prefix := cleanTarget + "/"
	var matches []string
	for _, id := range append(append([]string{}, cat.distroIDs...), cat.serviceIDs...) {
		if strings.HasPrefix(id, prefix) {
			matches = append(matches, id)
		}
	}
	if len(matches) == 0 {
		return nil, fmt.Errorf("%w: %s", ErrEmbeddedSpecNotFound, target)
	}
	return matches, nil
}

// BuildEmbeddedSpec loads the named synthesized specification and executes Packer via packerfactory.
func BuildEmbeddedSpec(ctx context.Context, projectRoot, name string, env []string, out *ui.Printer) error {
	spec, err := LoadSpecFromRoot(projectRoot, name)
	if err != nil {
		return err
	}
	return packerfactory.BuildSpec(ctx, projectRoot, spec, env, uiLogger{out})
}
