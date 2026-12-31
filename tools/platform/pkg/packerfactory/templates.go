package packerfactory

import (
	"bytes"
	"embed"
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"text/template"
)

//go:embed templates/*.tmpl templates/http/* templates/cloud-init/*
var embeddedTemplates embed.FS

type provisioningMode string

const (
	modeNone          provisioningMode = "none"
	modeAutoinstall   provisioningMode = "autoinstall"
	modeCloudInitDisk provisioningMode = "cloud-init-disk"
)

type templateContext struct {
	ImageSpec
	Mode                  provisioningMode
	DiskImage             bool
	UsesAutoinstall       bool
	UsesCloudInitUserData bool
	BootCommand           []string
	DistroShellInline     []string
}

func resolveProvisioningMode(spec ImageSpec, profile distroProfile) provisioningMode {
	if spec.Stage == StageServices {
		if profile.usesCloudInitUserData {
			return modeCloudInitDisk
		}
		return modeNone
	}
	if spec.Stage != StageDistro {
		return modeNone
	}
	if spec.OS.DiskImage {
		return modeCloudInitDisk
	}
	if profile.usesCloudInitAutoinstall {
		return modeAutoinstall
	}
	return modeNone
}

func resolveBootCommand(spec ImageSpec, profile distroProfile, mode provisioningMode) []string {
	if spec.Stage != StageDistro || mode == modeCloudInitDisk {
		return nil
	}
	if len(spec.OS.BootCommand) > 0 {
		return spec.OS.BootCommand
	}
	return profile.bootCommand
}

func selectTemplateAssetDirs(mode provisioningMode) []string {
	if mode == modeCloudInitDisk {
		return []string{"templates/cloud-init"}
	}
	return []string{"templates/http"}
}

func buildDistroTemplateContext(spec ImageSpec, profile distroProfile, inline []string) templateContext {
	mode := resolveProvisioningMode(spec, profile)
	return templateContext{
		ImageSpec:             spec,
		Mode:                  mode,
		DiskImage:             mode == modeCloudInitDisk,
		UsesAutoinstall:       mode == modeAutoinstall,
		UsesCloudInitUserData: mode == modeCloudInitDisk,
		BootCommand:           resolveBootCommand(spec, profile, mode),
		DistroShellInline:     inline,
	}
}

func buildTemplateContext(spec ImageSpec) (templateContext, error) {
	if spec.Stage != StageDistro && spec.Stage != StageServices {
		return templateContext{}, fmt.Errorf("%w: unsupported stage %q", ErrInvalidImageSpec, spec.Stage)
	}
	profile, inline, err := resolveDistroProfile(spec.OS)
	if err != nil {
		return templateContext{}, err
	}
	if spec.Stage == StageDistro {
		return buildDistroTemplateContext(spec, profile, inline), nil
	}
	mode := resolveProvisioningMode(spec, profile)
	return templateContext{
		ImageSpec:             spec,
		Mode:                  mode,
		UsesCloudInitUserData: mode == modeCloudInitDisk,
	}, nil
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
	for _, embedDir := range selectTemplateAssetDirs(tplCtx.Mode) {
		destDir := filepath.Join(targetDir, filepath.FromSlash(strings.TrimPrefix(embedDir, "templates/")))
		if err := copyEmbeddedDir(embedDir, destDir); err != nil {
			return err
		}
	}
	return nil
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
	if spec.VNCPortMin > 0 && spec.VNCPortMax >= spec.VNCPortMin {
		vars["vnc_port_min"] = spec.VNCPortMin
		vars["vnc_port_max"] = spec.VNCPortMax
	}
	if spec.VMName != "" {
		vars["vm_name"] = spec.VMName
	}
	if spec.AnsibleGroup != "" {
		vars["ansible_group"] = spec.AnsibleGroup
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
