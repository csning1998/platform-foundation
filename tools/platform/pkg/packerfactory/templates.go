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

//go:embed templates/*.tmpl templates/http/*
var embeddedTemplates embed.FS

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
