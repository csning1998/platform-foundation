package packerops

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"platform/internal/ui"
)

const validDistroSpecYAML = `name: example-distro
stage: distro
vnc_port: 5990
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
os_spec:
  distro: ubuntu
  version: "24"
  iso_url: https://example.invalid/ubuntu-24.iso
  iso_checksum: sha256:0123456789abcdef
`

const validServiceSpecYAML = `name: example-service
stage: services
vnc_port: 5993
source_image: ../output/example-distro/example-distro.qcow2
collection_version: 0.2.4
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
os_spec:
  distro: ubuntu
  version: "24"
`

func TestLoadImageSpec_ParsesValidDistroAndServiceSpecs(t *testing.T) {
	dir := t.TempDir()
	distroPath := filepath.Join(dir, "example-distro.yaml")
	servicePath := filepath.Join(dir, "example-service.yaml")
	mustWriteFile(t, distroPath, validDistroSpecYAML)
	mustWriteFile(t, servicePath, validServiceSpecYAML)

	distro, err := LoadImageSpec(distroPath)
	if err != nil {
		t.Fatalf("LoadImageSpec(distro): %v", err)
	}
	if distro.Name != "example-distro" || distro.Stage != StageDistro || distro.VNCPort != 5990 || distro.OS.ISOURL == "" {
		t.Errorf("distro = %+v, want populated distro spec", distro)
	}

	service, err := LoadImageSpec(servicePath)
	if err != nil {
		t.Fatalf("LoadImageSpec(service): %v", err)
	}
	if service.Name != "example-service" || service.Stage != StageServices || service.CollectionVersion != "0.2.4" || service.SourceImage == "" {
		t.Errorf("service = %+v, want populated service spec", service)
	}
}

func TestLoadImageSpec_RejectsInvalidSpecs(t *testing.T) {
	cases := map[string]string{
		"missing name":                  strings.Replace(validDistroSpecYAML, "name: example-distro\n", "", 1),
		"invalid stage":                 strings.Replace(validDistroSpecYAML, "stage: distro", "stage: unknown", 1),
		"distro missing iso_url":        strings.Replace(validDistroSpecYAML, "  iso_url: https://example.invalid/ubuntu-24.iso\n", "", 1),
		"services missing source_image": strings.Replace(validServiceSpecYAML, "source_image: ../output/example-distro/example-distro.qcow2\n", "", 1),
		"invalid vnc_port":              strings.Replace(validDistroSpecYAML, "vnc_port: 5990", "vnc_port: 80", 1),
		"zero cpus":                     strings.Replace(validDistroSpecYAML, "cpus: 2", "cpus: 0", 1),
		"missing playbook":              strings.Replace(validDistroSpecYAML, "playbook: ansible/playbooks/provision_base_image.yaml\n", "", 1),
		"missing os distro":             strings.Replace(validDistroSpecYAML, "  distro: ubuntu\n", "", 1),
		"invalid yaml syntax":           ":\n  - [\n",
	}
	for name, body := range cases {
		t.Run(name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "spec.yaml")
			mustWriteFile(t, path, body)
			_, err := LoadImageSpec(path)
			if !errors.Is(err, ErrInvalidImageSpec) {
				t.Errorf("LoadImageSpec(%s) error = %v, want ErrInvalidImageSpec", name, err)
			}
		})
	}
}

func TestLoadImageSpec_ReportsMissingFile(t *testing.T) {
	_, err := LoadImageSpec(filepath.Join(t.TempDir(), "absent.yaml"))
	if !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("LoadImageSpec(absent) error = %v, want os.ErrNotExist", err)
	}
}

func TestMaterializeTemplates_ExtractsEmbeddedTemplatesForEachStage(t *testing.T) {
	for _, stage := range []Stage{StageDistro, StageServices} {
		t.Run(string(stage), func(t *testing.T) {
			dir := t.TempDir()
			if err := MaterializeTemplates(stage, dir); err != nil {
				t.Fatalf("MaterializeTemplates(%s): %v", stage, err)
			}
			for _, rel := range []string{
				"build.pkr.hcl",
				"source.pkr.hcl",
				"variables.pkr.hcl",
				filepath.Join("http", "user-data"),
				filepath.Join("http", "meta-data"),
			} {
				info, err := os.Stat(filepath.Join(dir, rel))
				if err != nil || info.Size() == 0 {
					t.Errorf("materialized %s = (%v, %v), want non-empty file", rel, info, err)
				}
			}
		})
	}
}

func TestMaterializeTemplates_RejectsUnsupportedStage(t *testing.T) {
	err := MaterializeTemplates(Stage("unknown"), t.TempDir())
	if !errors.Is(err, ErrInvalidImageSpec) {
		t.Fatalf("MaterializeTemplates(unknown) error = %v, want ErrInvalidImageSpec", err)
	}
}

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
	if got["source_image"] != "/abs/source.qcow2" || got["source_image_checksum"] != "sha256:abcd" {
		t.Errorf("source_image/checksum = (%v, %v), want (/abs/source.qcow2, sha256:abcd)", got["source_image"], got["source_image_checksum"])
	}
}

func TestBuildFromSpec_RunsPackerInTempDirAndCleansUp(t *testing.T) {
	root := t.TempDir()
	specPath := filepath.Join(root, "packer", "specs", "example-service.yaml")
	mustMkdirAll(t, filepath.Dir(specPath))
	mustMkdirAll(t, filepath.Join(root, "ansible", "playbooks"))
	mustWriteFile(t, filepath.Join(root, "ansible", "ansible.cfg"), "[defaults]\n")
	mustWriteFile(t, filepath.Join(root, "ansible", "playbooks", "provision_base_image.yaml"), "---\n")
	mustWriteFile(t, specPath, validServiceSpecYAML)

	binDir := t.TempDir()
	logPath := filepath.Join(t.TempDir(), "packer.log")
	workDirRecord := filepath.Join(t.TempDir(), "workdir")
	fakePacker := "#!/bin/sh\n" +
		"set -eu\n" +
		"pwd > \"" + workDirRecord + "\"\n" +
		"echo \"$*\" >> \"" + logPath + "\"\n" +
		"if [ \"$1\" = \"build\" ]; then\n" +
		"  out_dir=$(sed -n 's/.*\"output_directory\": \"\\([^\"]*\\)\".*/\\1/p' spec.auto.pkrvars.json)\n" +
		"  mkdir -p \"$out_dir\"\n" +
		"  printf 'fake-qcow2' > \"$out_dir/example-service.qcow2\"\n" +
		"fi\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(fakePacker), 0o755); err != nil {
		t.Fatalf("write fake packer: %v", err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	out := ui.New(discard{}, discard{})
	if err := BuildFromSpec(t.Context(), root, specPath, os.Environ(), out); err != nil {
		t.Fatalf("BuildFromSpec: %v", err)
	}

	logBytes, err := os.ReadFile(logPath)
	if err != nil {
		t.Fatalf("read packer log: %v", err)
	}
	logText := string(logBytes)
	if !strings.Contains(logText, "init .") || !strings.Contains(logText, "build .") {
		t.Errorf("packer log = %q, want both 'init .' and 'build .'", logText)
	}

	sumPath := filepath.Join(root, "packer", "output", "example-service", "example-service.qcow2.sha256")
	if _, err := os.Stat(sumPath); err != nil {
		t.Errorf("checksum missing at %s: %v", sumPath, err)
	}

	workDirBytes, err := os.ReadFile(workDirRecord)
	if err != nil {
		t.Fatalf("read workdir record: %v", err)
	}
	workDir := strings.TrimSpace(string(workDirBytes))
	if _, err := os.Stat(workDir); !os.IsNotExist(err) {
		t.Errorf("temporary template dir %s still exists after BuildFromSpec", workDir)
	}
}

func TestBuildFromSpec_PropagatesErrors(t *testing.T) {
	cases := []struct {
		name      string
		setupSpec func(t *testing.T, root string) string
		wantErr   string
	}{
		{
			name: "invalid spec",
			setupSpec: func(t *testing.T, root string) string {
				return filepath.Join(root, "missing.yaml")
			},
			wantErr: "read image spec",
		},
		{
			name: "packer command failure",
			setupSpec: func(t *testing.T, root string) string {
				specPath := filepath.Join(root, "packer", "specs", "example-service.yaml")
				mustMkdirAll(t, filepath.Dir(specPath))
				mustWriteFile(t, specPath, validServiceSpecYAML)
				binDir := t.TempDir()
				if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte("#!/bin/sh\nexit 1\n"), 0o755); err != nil {
					t.Fatalf("write fake packer: %v", err)
				}
				t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))
				return specPath
			},
			wantErr: "packer init .",
		},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			root := t.TempDir()
			specPath := c.setupSpec(t, root)
			out := ui.New(discard{}, discard{})
			err := BuildFromSpec(t.Context(), root, specPath, os.Environ(), out)
			if err == nil || !strings.Contains(err.Error(), c.wantErr) {
				t.Fatalf("BuildFromSpec(%s) error = %v, want error containing %q", c.name, err, c.wantErr)
			}
		})
	}
}
