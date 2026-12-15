package packerops

import (
	"fmt"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"slices"
	"sort"
	"strings"

	"gopkg.in/yaml.v3"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

const (
	defaultVNCPortMin = 5900
	defaultVNCPortMax = 6000
)

// ServiceTemplate declares an OS-independent service image template under specs/services/.
type ServiceTemplate struct {
	Env            string                     `yaml:"env"`
	Service        string                     `yaml:"service"`
	ServiceVersion string                     `yaml:"service_version,omitempty"`
	Versions       []string                   `yaml:"versions,omitempty"`
	DistroVersions map[string][]string        `yaml:"distro_versions,omitempty"`
	VersionVar     string                     `yaml:"version_var,omitempty"`
	Distros        []string                   `yaml:"distros,omitempty"`
	Playbook       string                     `yaml:"playbook"`
	AnsibleDir     string                     `yaml:"ansible_dir,omitempty"`
	AnsibleConfig  string                     `yaml:"ansible_config,omitempty"`
	ExtraVars      map[string]string          `yaml:"extra_vars,omitempty"`
	Common         packerfactory.HardwareSpec `yaml:"common_spec"`
}

type synthesizedCatalog struct {
	specs      map[string]packerfactory.ImageSpec
	distroIDs  []string
	serviceIDs []string
}

func resolveSpecsFS(projectRoot string) fs.FS {
	if projectRoot != "" {
		candidate := filepath.Join(projectRoot, "tools", "platform", "internal", "packerops")
		if info, err := os.Stat(filepath.Join(candidate, "specs")); err == nil && info.IsDir() {
			return os.DirFS(candidate)
		}
	}
	return embeddedSpecs
}

func walkYAMLFiles(fsys fs.FS, rootDir string) ([]string, error) {
	var paths []string
	err := fs.WalkDir(fsys, rootDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if !d.IsDir() && strings.HasSuffix(d.Name(), ".yaml") {
			paths = append(paths, p)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	sort.Strings(paths)
	return paths, nil
}

func normalizeDistroSpec(spec packerfactory.ImageSpec) (targetID string, normalized packerfactory.ImageSpec) {
	targetID = path.Join("distro", spec.Name)
	spec.OutputSubdir = targetID
	spec.VMName = "base.qcow2"
	spec.AnsibleGroup = spec.Name
	if spec.VNCPort == 0 && spec.VNCPortMin == 0 {
		spec.VNCPortMin = defaultVNCPortMin
		spec.VNCPortMax = defaultVNCPortMax
	}
	return targetID, spec
}

func loadDistroCatalog(fsys fs.FS) ([]string, map[string]packerfactory.ImageSpec, error) {
	files, err := walkYAMLFiles(fsys, "specs/distros")
	if err != nil {
		return nil, nil, fmt.Errorf("packerops: walk distro specs: %w", err)
	}
	specs := make(map[string]packerfactory.ImageSpec, len(files))
	ids := make([]string, 0, len(files))
	for _, specPath := range files {
		raw, err := fs.ReadFile(fsys, specPath)
		if err != nil {
			return nil, nil, fmt.Errorf("packerops: read distro spec %s: %w", specPath, err)
		}
		spec, err := packerfactory.LoadImageSpecBytes(raw, specPath)
		if err != nil {
			return nil, nil, err
		}
		if spec.Stage != packerfactory.StageDistro {
			return nil, nil, fmt.Errorf("%w: %s has stage %q, want distro", ErrInvalidImageSpec, specPath, spec.Stage)
		}
		id, normalized := normalizeDistroSpec(spec)
		specs[id] = normalized
		ids = append(ids, id)
	}
	sort.Strings(ids)
	return ids, specs, nil
}

func loadServiceTemplates(fsys fs.FS) ([]ServiceTemplate, error) {
	files, err := walkYAMLFiles(fsys, "specs/services")
	if err != nil {
		return nil, fmt.Errorf("packerops: walk service templates: %w", err)
	}
	templates := make([]ServiceTemplate, 0, len(files))
	for _, tplPath := range files {
		raw, err := fs.ReadFile(fsys, tplPath)
		if err != nil {
			return nil, fmt.Errorf("packerops: read service template %s: %w", tplPath, err)
		}
		var tpl ServiceTemplate
		if err := yaml.Unmarshal(raw, &tpl); err != nil {
			return nil, fmt.Errorf("%w: parse %s: %w", ErrInvalidImageSpec, tplPath, err)
		}
		if err := validateServiceTemplate(tpl, tplPath); err != nil {
			return nil, err
		}
		templates = append(templates, tpl)
	}
	return templates, nil
}

func validateServiceTemplate(tpl ServiceTemplate, tplPath string) error {
	if tpl.Env == "" || tpl.Service == "" || tpl.Playbook == "" {
		return fmt.Errorf("%w: %s requires env, service, and playbook", ErrInvalidImageSpec, tplPath)
	}
	if tpl.Common.CPUs <= 0 || tpl.Common.Memory <= 0 || tpl.Common.DiskSize <= 0 {
		return fmt.Errorf("%w: %s common_spec must be positive", ErrInvalidImageSpec, tplPath)
	}
	if len(tpl.DistroVersions) > 0 {
		if len(tpl.Versions) > 0 || tpl.ServiceVersion != "" {
			return fmt.Errorf("%w: %s cannot set both distro_versions and versions/service_version", ErrInvalidImageSpec, tplPath)
		}
		if len(tpl.Distros) > 0 {
			return fmt.Errorf("%w: %s cannot set both distro_versions and distros", ErrInvalidImageSpec, tplPath)
		}
		for distroKey, vers := range tpl.DistroVersions {
			if len(vers) == 0 {
				return fmt.Errorf("%w: %s distro_versions[%q] must be non-empty", ErrInvalidImageSpec, tplPath, distroKey)
			}
		}
	}
	return nil
}

func distroMatchesTemplate(distro packerfactory.ImageSpec, allowlist []string) bool {
	if len(allowlist) == 0 {
		return true
	}
	return slices.Contains(allowlist, distro.OS.Distro) || slices.Contains(allowlist, distro.Name)
}

func resolveDistroTemplateVersions(distro packerfactory.ImageSpec, tpl ServiceTemplate) ([]string, bool) {
	if len(tpl.DistroVersions) > 0 {
		if vers, ok := tpl.DistroVersions[distro.Name]; ok {
			return vers, true
		}
		if vers, ok := tpl.DistroVersions[distro.OS.Distro]; ok {
			return vers, true
		}
		return nil, false
	}
	if !distroMatchesTemplate(distro, tpl.Distros) {
		return nil, false
	}
	return resolveTemplateVersions(tpl), true
}

func resolveTemplateVersions(tpl ServiceTemplate) []string {
	if len(tpl.Versions) > 0 {
		return tpl.Versions
	}
	if tpl.ServiceVersion != "" {
		return []string{tpl.ServiceVersion}
	}
	return []string{""}
}

func buildServiceExtraVars(tpl ServiceTemplate, svcVersion string) map[string]string {
	if len(tpl.ExtraVars) == 0 && svcVersion == "" {
		return nil
	}
	out := make(map[string]string, len(tpl.ExtraVars)+2)
	for k, v := range tpl.ExtraVars {
		out[k] = v
	}
	if svcVersion != "" {
		out["service_version"] = svcVersion
		if tpl.VersionVar != "" {
			out[tpl.VersionVar] = svcVersion
		}
	}
	return out
}

func synthesizeServiceSpec(distroID string, distro packerfactory.ImageSpec, tpl ServiceTemplate, svcVersion string) (string, packerfactory.ImageSpec) {
	svcLeaf := tpl.Service
	if svcVersion != "" {
		svcLeaf += "-" + svcVersion
	}
	targetID := path.Join("services", distro.Name, svcLeaf)
	imgName := distro.Name + "-" + svcLeaf

	return targetID, packerfactory.ImageSpec{
		Name:          imgName,
		Stage:         packerfactory.StageServices,
		VNCPortMin:    defaultVNCPortMin,
		VNCPortMax:    defaultVNCPortMax,
		OutputSubdir:  path.Join("services", distro.Name),
		VMName:        svcLeaf + ".qcow2",
		AnsibleGroup:  tpl.Env + "-" + tpl.Service,
		SourceImage:   path.Join("packer", "output", distroID, distro.VMName),
		Playbook:      tpl.Playbook,
		AnsibleDir:    tpl.AnsibleDir,
		AnsibleConfig: tpl.AnsibleConfig,
		ExtraVars:     buildServiceExtraVars(tpl, svcVersion),
		Common:        tpl.Common,
		OS: packerfactory.OSSpec{
			Distro:         distro.OS.Distro,
			Version:        distro.OS.Version,
			PackageManager: distro.OS.PackageManager,
		},
	}
}

func validateDistroVersionKeys(templates []ServiceTemplate, distroIDs []string, specs map[string]packerfactory.ImageSpec) error {
	known := make(map[string]struct{}, len(distroIDs)*2)
	for _, dID := range distroIDs {
		distro := specs[dID]
		known[distro.Name] = struct{}{}
		known[distro.OS.Distro] = struct{}{}
	}
	for _, tpl := range templates {
		if len(tpl.DistroVersions) == 0 {
			continue
		}
		keys := make([]string, 0, len(tpl.DistroVersions))
		for distroKey := range tpl.DistroVersions {
			keys = append(keys, distroKey)
		}
		sort.Strings(keys)
		for _, distroKey := range keys {
			if _, ok := known[distroKey]; !ok {
				return fmt.Errorf("%w: service %s/%s distro_versions key %q matches no loaded distro", ErrInvalidImageSpec, tpl.Env, tpl.Service, distroKey)
			}
		}
	}
	return nil
}

func loadCatalog(projectRoot string) (synthesizedCatalog, error) {
	fsys := resolveSpecsFS(projectRoot)
	distroIDs, specs, err := loadDistroCatalog(fsys)
	if err != nil {
		return synthesizedCatalog{}, err
	}
	templates, err := loadServiceTemplates(fsys)
	if err != nil {
		return synthesizedCatalog{}, err
	}
	if err := validateDistroVersionKeys(templates, distroIDs, specs); err != nil {
		return synthesizedCatalog{}, err
	}

	var serviceIDs []string
	for _, dID := range distroIDs {
		distro := specs[dID]
		for _, tpl := range templates {
			versions, ok := resolveDistroTemplateVersions(distro, tpl)
			if !ok {
				continue
			}
			for _, ver := range versions {
				sID, svcSpec := synthesizeServiceSpec(dID, distro, tpl, ver)
				specs[sID] = svcSpec
				serviceIDs = append(serviceIDs, sID)
			}
		}
	}
	sort.Strings(serviceIDs)
	return synthesizedCatalog{specs: specs, distroIDs: distroIDs, serviceIDs: serviceIDs}, nil
}
