package packerops

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func assertUbuntu26DistroSpec(t *testing.T) {
	t.Helper()
	distro, err := LoadEmbeddedSpec("distro/ubuntu-26.04")
	if err != nil {
		t.Errorf("LoadEmbeddedSpec(distro/ubuntu-26.04): %v", err)
		return
	}
	if distro.Stage != packerfactory.StageDistro || distro.OS.Distro != "ubuntu" || distro.OS.Version != "26.04" {
		t.Errorf("ubuntu-26.04 stage/os = (%q, %q, %q), want (distro, ubuntu, 26.04)", distro.Stage, distro.OS.Distro, distro.OS.Version)
	}
	if distro.OutputSubdir != "distro/ubuntu-26.04" || distro.VMName != "base.qcow2" {
		t.Errorf("ubuntu-26.04 output/vm_name = (%q, %q), want (distro/ubuntu-26.04, base.qcow2)", distro.OutputSubdir, distro.VMName)
	}
	if distro.OS.ISOURL == "" || distro.OS.ISOChecksum == "" {
		t.Errorf("ubuntu-26.04 iso_url/iso_checksum must be non-empty")
	}
}

func TestEmbeddedSpecs_HAProxyUsesUbuntu26Distro(t *testing.T) {
	assertUbuntu26DistroSpec(t)

	haproxy, err := LoadEmbeddedSpec("services/ubuntu-26.04/haproxy-3.2")
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(services/ubuntu-26.04/haproxy-3.2): %v", err)
	}
	if haproxy.Stage != packerfactory.StageServices || haproxy.OS.Distro != "ubuntu" || haproxy.OS.Version != "26.04" {
		t.Errorf("haproxy stage/os = (%q, %q, %q), want (services, ubuntu, 26.04)", haproxy.Stage, haproxy.OS.Distro, haproxy.OS.Version)
	}
	if haproxy.AnsibleGroup != "baremetal-haproxy" || haproxy.OutputSubdir != "services/ubuntu-26.04" || haproxy.VMName != "haproxy-3.2.qcow2" {
		t.Errorf("haproxy group/output/vm_name = (%q, %q, %q), want (baremetal-haproxy, services/ubuntu-26.04, haproxy-3.2.qcow2)", haproxy.AnsibleGroup, haproxy.OutputSubdir, haproxy.VMName)
	}
	if haproxy.ExtraVars["service_version"] != "3.2" || haproxy.ExtraVars["base_baremetal_haproxy_version"] != "3.2" {
		t.Errorf("haproxy extra_vars = %v, want service_version=3.2 and base_baremetal_haproxy_version=3.2", haproxy.ExtraVars)
	}
	const wantSource = "packer/output/distro/ubuntu-26.04/base.qcow2"
	if haproxy.SourceImage != wantSource {
		t.Errorf("haproxy source_image = %q, want %q", haproxy.SourceImage, wantSource)
	}
}

func TestEmbeddedSpecs_HAProxyVersionMatrix(t *testing.T) {
	haproxy24, err := LoadEmbeddedSpec("services/ubuntu-24.04/haproxy-2.8")
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(services/ubuntu-24.04/haproxy-2.8): %v", err)
	}
	if haproxy24.OS.Version != "24.04" || haproxy24.VMName != "haproxy-2.8.qcow2" {
		t.Errorf("haproxy24 os/vm_name = (%q, %q), want (24.04, haproxy-2.8.qcow2)", haproxy24.OS.Version, haproxy24.VMName)
	}
	if haproxy24.ExtraVars["base_baremetal_haproxy_version"] != "2.8" {
		t.Errorf("haproxy24 extra_vars = %v, want base_baremetal_haproxy_version=2.8", haproxy24.ExtraVars)
	}
	if _, err := LoadEmbeddedSpec("services/ubuntu-24.04/haproxy-3.2"); err == nil {
		t.Error("LoadEmbeddedSpec(services/ubuntu-24.04/haproxy-3.2) succeeded; want error because Ubuntu 24.04 ships HAProxy 2.8")
	}
}

func TestValidateServiceTemplate_DistroVersions(t *testing.T) {
	base := ServiceTemplate{
		Env:      "baremetal",
		Service:  "example-service",
		Playbook: "ansible/playbooks/provision_base_image.yaml",
		Common:   packerfactory.HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
	}

	both := base
	both.Versions = []string{"1.0"}
	both.DistroVersions = map[string][]string{"ubuntu-24.04": {"1.0"}}
	if err := validateServiceTemplate(both, "example.yaml"); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("validateServiceTemplate(both versions and distro_versions) = %v, want ErrInvalidImageSpec", err)
	}

	emptySlice := base
	emptySlice.DistroVersions = map[string][]string{"ubuntu-24.04": {}}
	if err := validateServiceTemplate(emptySlice, "example.yaml"); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("validateServiceTemplate(empty distro_versions slice) = %v, want ErrInvalidImageSpec", err)
	}

	bothDistros := base
	bothDistros.Distros = []string{"ubuntu-24.04"}
	bothDistros.DistroVersions = map[string][]string{"ubuntu-24.04": {"1.0"}}
	if err := validateServiceTemplate(bothDistros, "example.yaml"); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("validateServiceTemplate(both distros and distro_versions) = %v, want ErrInvalidImageSpec", err)
	}
}

func TestLoadCatalog_RejectsUnknownDistroVersionsKey(t *testing.T) {
	root := t.TempDir()
	distrosDir := filepath.Join(root, "tools", "platform", "internal", "packerops", "specs", "distros")
	servicesDir := filepath.Join(root, "tools", "platform", "internal", "packerops", "specs", "services")
	if err := os.MkdirAll(distrosDir, 0o755); err != nil {
		t.Fatalf("MkdirAll(distrosDir): %v", err)
	}
	if err := os.MkdirAll(servicesDir, 0o755); err != nil {
		t.Fatalf("MkdirAll(servicesDir): %v", err)
	}

	distroYAML := `---
name: ubuntu-24.04
stage: distro
vnc_port_min: 5900
vnc_port_max: 6000
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
os_spec:
  distro: ubuntu
  version: "24.04"
  iso_url: https://releases.ubuntu.com/noble/ubuntu-24.04.3-live-server-amd64.iso
  iso_checksum: sha256:c3514bf0056180d09376462a7a1b4f213c1d6e8ea67fae5c25099c6fd3d8274b
`
	if err := os.WriteFile(filepath.Join(distrosDir, "ubuntu-24.04.yaml"), []byte(distroYAML), 0o600); err != nil {
		t.Fatalf("WriteFile(distro): %v", err)
	}

	serviceYAML := `---
env: baremetal
service: example
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
distro_versions:
  ubuntu-2604:
    - "3.2"
`
	if err := os.WriteFile(filepath.Join(servicesDir, "example.yaml"), []byte(serviceYAML), 0o600); err != nil {
		t.Fatalf("WriteFile(service): %v", err)
	}

	if _, err := loadCatalog(root); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("loadCatalog(unknown distro_versions key) = %v, want ErrInvalidImageSpec", err)
	}
}

func assertRockyRKE2Spec(t *testing.T, rocky string) {
	t.Helper()
	distro, err := LoadEmbeddedSpec("distro/" + rocky)
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(distro/%s): %v", rocky, err)
	}
	if distro.OS.Distro != "rocky" || !distro.OS.DiskImage {
		t.Errorf("%s os = %+v, want rocky with disk_image=true", rocky, distro.OS)
	}
	services, err := ResolveTargets("", "services/"+rocky)
	if err != nil {
		t.Fatalf("ResolveTargets(services/%s): %v", rocky, err)
	}
	want := "services/" + rocky + "/rke2-1.37.4-rke2r1"
	if len(services) != 1 || services[0] != want {
		t.Errorf("services/%s = %v, want [%s]", rocky, services, want)
	}
	spec, err := LoadEmbeddedSpec(want)
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(%s): %v", want, err)
	}
	if spec.AnsibleGroup != "kubernetes-rke2" || spec.ExtraVars["base_kubernetes_rke2_version"] != "1.37.4-rke2r1" {
		t.Errorf("%s = (group=%q, extra=%v), want (kubernetes-rke2, base_kubernetes_rke2_version=1.37.4-rke2r1)", want, spec.AnsibleGroup, spec.ExtraVars)
	}
}

func TestEmbeddedSpecs_RockyAndUbuntuRemainIsolated(t *testing.T) {
	for _, rocky := range []string{"rocky-9.9", "rocky-10.3"} {
		assertRockyRKE2Spec(t, rocky)
	}

	for _, ubuntu := range []string{"ubuntu-24.04", "ubuntu-26.04"} {
		if _, err := LoadEmbeddedSpec("services/" + ubuntu + "/rke2-1.37.4-rke2r1"); !errors.Is(err, ErrEmbeddedSpecNotFound) {
			t.Errorf("unexpected rke2 service synthesized for %s: err=%v", ubuntu, err)
		}
	}
}
