package packerfactory

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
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

func TestLoadImageSpecBytes_ParsesAndValidatesSpecs(t *testing.T) {
	distro, err := LoadImageSpecBytes([]byte(validDistroSpecYAML), "example-distro.yaml")
	if err != nil {
		t.Fatalf("LoadImageSpecBytes(distro): %v", err)
	}
	if distro.Name != "example-distro" || distro.Stage != StageDistro || distro.VNCPort != 5990 || distro.OS.ISOURL == "" {
		t.Errorf("distro = %+v, want populated distro spec", distro)
	}

	service, err := LoadImageSpecBytes([]byte(validServiceSpecYAML), "example-service.yaml")
	if err != nil {
		t.Fatalf("LoadImageSpecBytes(service): %v", err)
	}
	if service.Name != "example-service" || service.Stage != StageServices || service.CollectionVersion != "0.2.4" || service.SourceImage == "" {
		t.Errorf("service = %+v, want populated service spec", service)
	}

	invalid := map[string]string{
		"missing name":                  strings.Replace(validDistroSpecYAML, "name: example-distro\n", "", 1),
		"invalid stage":                 strings.Replace(validDistroSpecYAML, "stage: distro", "stage: unknown", 1),
		"distro missing iso_url":        strings.Replace(validDistroSpecYAML, "  iso_url: https://example.invalid/ubuntu-24.iso\n", "", 1),
		"services missing source_image": strings.Replace(validServiceSpecYAML, "source_image: ../output/example-distro/example-distro.qcow2\n", "", 1),
		"invalid vnc_port":              strings.Replace(validDistroSpecYAML, "vnc_port: 5990", "vnc_port: 80", 1),
		"missing playbook":              strings.Replace(validDistroSpecYAML, "playbook: ansible/playbooks/provision_base_image.yaml\n", "", 1),
		"zero cpus":                     strings.Replace(validDistroSpecYAML, "cpus: 2", "cpus: 0", 1),
		"missing os distro":             strings.Replace(validDistroSpecYAML, "  distro: ubuntu\n", "", 1),
		"invalid yaml":                  ":\n  - [\n",
	}
	for name, body := range invalid {
		t.Run(name, func(t *testing.T) {
			_, err := LoadImageSpecBytes([]byte(body), name+".yaml")
			if !errors.Is(err, ErrInvalidImageSpec) {
				t.Errorf("LoadImageSpecBytes(%s) error = %v, want ErrInvalidImageSpec", name, err)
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

func TestLoadImageSpecBytes_RejectsPathTraversalNames(t *testing.T) {
	for _, badName := range []string{".", "..", "../escape", "a/b", `a\b`} {
		t.Run("name_"+badName, func(t *testing.T) {
			raw := strings.Replace(validDistroSpecYAML, "name: example-distro", "name: "+badName, 1)
			if _, err := LoadImageSpecBytes([]byte(raw), "bad.yaml"); !errors.Is(err, ErrInvalidImageSpec) {
				t.Errorf("LoadImageSpecBytes(name=%q) error = %v, want ErrInvalidImageSpec", badName, err)
			}
		})
	}
	for _, field := range []struct {
		old string
		new string
	}{
		{"  distro: ubuntu", "  distro: ../ubuntu"},
		{`  version: "24"`, `  version: "24/../../bad"`},
	} {
		t.Run(field.old, func(t *testing.T) {
			raw := strings.Replace(validDistroSpecYAML, field.old, field.new, 1)
			if _, err := LoadImageSpecBytes([]byte(raw), "bad-os.yaml"); !errors.Is(err, ErrInvalidImageSpec) {
				t.Errorf("LoadImageSpecBytes(%q) error = %v, want ErrInvalidImageSpec", field.new, err)
			}
		})
	}
}

func TestSynthesizedSpecFields_OutputSubdirVMNameAnsibleGroupAndVNCRange(t *testing.T) {
	spec := ImageSpec{
		Name:         "ubuntu-26.04-baremetal-vault",
		Stage:        StageServices,
		VNCPortMin:   5900,
		VNCPortMax:   6000,
		OutputSubdir: "services/ubuntu/26.04/baremetal/baremetal-vault",
		VMName:       "ubuntu-26.04-baremetal-vault.qcow2",
		AnsibleGroup: "baremetal-vault",
		SourceImage:  "packer/output/distro/ubuntu/ubuntu-26.04/ubuntu-26.04.qcow2",
		Playbook:     "ansible/playbooks/provision_base_image.yaml",
		Common:       HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
		OS:           OSSpec{Distro: "ubuntu", Version: "26.04"},
	}
	if err := validateImageSpec(spec); err != nil {
		t.Fatalf("validateImageSpec(synthesized): %v", err)
	}

	tplDir := t.TempDir()
	if err := MaterializeTemplates(spec, tplDir); err != nil {
		t.Fatalf("MaterializeTemplates: %v", err)
	}
	assertFileSubstrings(t, tplDir, map[string][]string{
		"source.pkr.hcl":    {"var.vm_name != \"\"", "var.vnc_port > 0 ? var.vnc_port : var.vnc_port_min"},
		"build.pkr.hcl":     {"var.ansible_group != \"\" ? var.ansible_group : var.build_name"},
		"variables.pkr.hcl": {"variable \"vm_name\"", "variable \"ansible_group\"", "variable \"vnc_port_min\""},
	}, true)

	varPath := filepath.Join(t.TempDir(), "spec.auto.pkrvars.json")
	if err := RenderSpecVarFile(spec, "/repo", spec.OutputSubdir, varPath); err != nil {
		t.Fatalf("RenderSpecVarFile: %v", err)
	}
	raw, err := os.ReadFile(varPath)
	if err != nil {
		t.Fatalf("read var file: %v", err)
	}
	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("unmarshal var file: %v", err)
	}
	if got["output_directory"] != spec.OutputSubdir || got["vm_name"] != spec.VMName || got["ansible_group"] != spec.AnsibleGroup {
		t.Errorf("rendered var file = %v, want output_subdir/vm_name/ansible_group", got)
	}

	outputRoot := t.TempDir()
	nested := filepath.Join(outputRoot, filepath.FromSlash(spec.OutputSubdir))
	if err := os.MkdirAll(nested, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := CleanSubdir(outputRoot, spec.OutputSubdir, "", noopLogger{}); err != nil {
		t.Fatalf("CleanSubdir: %v", err)
	}
	if _, err := os.Stat(nested); !os.IsNotExist(err) {
		t.Errorf("nested output %s still exists after CleanSubdir", nested)
	}
	if err := CleanSubdir(outputRoot, "../escape", "", noopLogger{}); err == nil {
		t.Error("CleanSubdir(../escape) = nil, want error")
	}
}

func TestLoadImageSpecBytes_AcceptsRockyCloudDiskImage(t *testing.T) {
	const rockySpecYAML = `name: rocky-9.9
stage: distro
vnc_port: 5988
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
os_spec:
  distro: rocky
  version: "9.9"
  disk_image: true
  iso_url: https://example.invalid/rocky-9.qcow2
  iso_checksum: sha256:1234
`
	spec, err := LoadImageSpecBytes([]byte(rockySpecYAML), "rocky-9.9.yaml")
	if err != nil {
		t.Fatalf("LoadImageSpecBytes(rocky): %v", err)
	}
	dir := t.TempDir()
	if err := MaterializeTemplates(spec, dir); err != nil {
		t.Fatalf("MaterializeTemplates(rocky): %v", err)
	}
	assertFileSubstrings(t, dir, map[string][]string{
		"source.pkr.hcl":    {`source "qemu" "guest"`, "disk_image   = true", "cloud-init/user-data"},
		"build.pkr.hcl":     {"dnf upgrade -y"},
		"variables.pkr.hcl": {"disk_image   = optional(bool, false)"},
	}, true)
	assertFileSubstrings(t, dir, map[string][]string{
		"source.pkr.hcl": {"boot_command", "http_directory", "autoinstall ds=nocloud;", "http/user-data"},
		"build.pkr.hcl":  {"apt-get dist-upgrade"},
	}, false)
	if _, err := os.Stat(filepath.Join(dir, "cloud-init", "user-data")); err != nil {
		t.Errorf("expected cloud-init/user-data in rocky dir: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, "http", "user-data")); !os.IsNotExist(err) {
		t.Errorf("unexpected Ubuntu http/user-data in rocky dir")
	}
}
