package packerfactory

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestRenderSpecVarFile_WritesResolvedJSONVars(t *testing.T) {
	spec := ImageSpec{
		Name:                "example-service",
		Stage:               StageServices,
		VNCPort:             5993,
		SourceImage:         "/abs/source.qcow2",
		SourceImageChecksum: "sha256:abcd",
		Playbook:            "ansible/playbooks/provision_base_image.yaml",
		Common:              HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
		OS:                  OSSpec{Distro: "ubuntu", Version: "24"},
	}
	outPath := filepath.Join(t.TempDir(), "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, "/repo", "/repo/packer/output/example-service", outPath); err != nil {
		t.Fatalf("RenderSpecVarFile: %v", err)
	}
	raw, err := os.ReadFile(outPath)
	if err != nil {
		t.Fatalf("read rendered var file: %v", err)
	}
	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("unmarshal rendered var file: %v", err)
	}
	for _, key := range []string{"build_name", "vnc_port", "output_directory", "playbook_file", "ansible_dir", "common_spec", "os_spec", "source_image", "source_image_checksum"} {
		if _, ok := got[key]; !ok {
			t.Errorf("rendered var file lacks %q: %v", key, got)
		}
	}
}

func TestRenderSpecVarFile_ReportsWriteError(t *testing.T) {
	spec, err := LoadImageSpecBytes([]byte(validDistroSpecYAML), "example-distro.yaml")
	if err != nil {
		t.Fatal(err)
	}
	missingParent := filepath.Join(t.TempDir(), "no-such-dir", "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, "/repo", "/repo/packer/output/example-distro", missingParent); err == nil {
		t.Fatal("RenderSpecVarFile into missing dir = nil, want error")
	}
}

func TestRenderSpecVarFile_EncodesExtraVarsInJSONInsteadOfTemplate(t *testing.T) {
	const trickyValue = `quote"slash\interp${var.x}`
	spec := ImageSpec{
		Name:        "example-service",
		Stage:       StageServices,
		VNCPort:     5993,
		SourceImage: "packer/output/example-distro/example-distro.qcow2",
		Playbook:    "ansible/playbooks/provision_base_image.yaml",
		ExtraVars:   map[string]string{"msg": trickyValue, "alpha": "1"},
		Common:      HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
		OS:          OSSpec{Distro: "ubuntu", Version: "24"},
	}

	tplDir := t.TempDir()
	if err := MaterializeTemplates(spec, tplDir); err != nil {
		t.Fatalf("MaterializeTemplates: %v", err)
	}
	assertFileSubstrings(t, tplDir, map[string][]string{"build.pkr.hcl": {"var.extra_vars"}}, true)
	assertFileSubstrings(t, tplDir, map[string][]string{"build.pkr.hcl": {`quote"slash`}}, false)

	varPath := filepath.Join(t.TempDir(), "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, "/repo", "example-service", varPath); err != nil {
		t.Fatalf("RenderSpecVarFile: %v", err)
	}
	raw, err := os.ReadFile(varPath)
	if err != nil {
		t.Fatalf("read var file: %v", err)
	}
	var decoded struct {
		ExtraVars []string `json:"extra_vars"`
	}
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatalf("unmarshal var file: %v", err)
	}
	want := []string{"--extra-vars", "alpha=1", "--extra-vars", "msg=" + trickyValue}
	if strings.Join(decoded.ExtraVars, "\n") != strings.Join(want, "\n") {
		t.Errorf("extra_vars = %#v, want %#v", decoded.ExtraVars, want)
	}
}

func assertAbsoluteVarPaths(t *testing.T, src string) {
	t.Helper()
	spec := ImageSpec{
		Name:        "example-service",
		Stage:       StageServices,
		VNCPort:     5993,
		SourceImage: src,
		Playbook:    "ansible/playbooks/provision_base_image.yaml",
		Common:      HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
		OS:          OSSpec{Distro: "ubuntu", Version: "24"},
	}
	outPath := filepath.Join(t.TempDir(), "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, ".", "example-service", outPath); err != nil {
		t.Fatalf("RenderSpecVarFile: %v", err)
	}
	raw, err := os.ReadFile(outPath)
	if err != nil {
		t.Fatalf("read var file: %v", err)
	}
	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("unmarshal var file: %v", err)
	}
	for _, key := range []string{"playbook_file", "ansible_dir", "ansible_config", "source_image"} {
		val, _ := got[key].(string)
		if !filepath.IsAbs(val) {
			t.Errorf("%s = %q, want absolute path", key, val)
		}
	}
}

func TestRenderSpecVarFile_NormalizesRelativeProjectRoot(t *testing.T) {
	for _, src := range []string{
		"packer/output/example-distro/example-distro.qcow2",
		"../output/example-distro/example-distro.qcow2",
	} {
		t.Run(src, func(t *testing.T) {
			assertAbsoluteVarPaths(t, src)
		})
	}
}

func assertAnsiblePathOverrides(t *testing.T, baseSpec ImageSpec, ansibleDir, ansibleConfig, wantDir, wantConfig string) {
	t.Helper()
	spec := baseSpec
	spec.AnsibleDir = ansibleDir
	spec.AnsibleConfig = ansibleConfig
	outPath := filepath.Join(t.TempDir(), "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, "/repo", "example-service", outPath); err != nil {
		t.Fatalf("RenderSpecVarFile: %v", err)
	}
	raw, err := os.ReadFile(outPath)
	if err != nil {
		t.Fatalf("read var file: %v", err)
	}
	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("unmarshal var file: %v", err)
	}
	if got["ansible_dir"] != wantDir {
		t.Errorf("ansible_dir = %v, want %q", got["ansible_dir"], wantDir)
	}
	if got["ansible_config"] != wantConfig {
		t.Errorf("ansible_config = %v, want %q", got["ansible_config"], wantConfig)
	}
}

func TestRenderSpecVarFile_SupportsAnsiblePathOverrides(t *testing.T) {
	baseSpec := ImageSpec{
		Name:        "example-service",
		Stage:       StageServices,
		VNCPort:     5993,
		SourceImage: "packer/output/example-distro/example-distro.qcow2",
		Playbook:    "ansible/playbooks/provision_base_image.yaml",
		Common:      HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
		OS:          OSSpec{Distro: "ubuntu", Version: "24"},
	}

	cases := []struct {
		name          string
		ansibleDir    string
		ansibleConfig string
		wantDir       string
		wantConfig    string
	}{
		{
			name:       "defaults",
			wantDir:    "/repo/ansible",
			wantConfig: "/repo/ansible/ansible.cfg",
		},
		{
			name:       "relative ansible_dir override",
			ansibleDir: "custom/ansible",
			wantDir:    "/repo/custom/ansible",
			wantConfig: "/repo/custom/ansible/ansible.cfg",
		},
		{
			name:          "relative ansible_config override",
			ansibleDir:    "custom/ansible",
			ansibleConfig: "custom/other.cfg",
			wantDir:       "/repo/custom/ansible",
			wantConfig:    "/repo/custom/other.cfg",
		},
		{
			name:          "absolute ansible_config override",
			ansibleConfig: "/etc/ansible/custom.cfg",
			wantDir:       "/repo/ansible",
			wantConfig:    "/etc/ansible/custom.cfg",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			assertAnsiblePathOverrides(t, baseSpec, tc.ansibleDir, tc.ansibleConfig, tc.wantDir, tc.wantConfig)
		})
	}
}
