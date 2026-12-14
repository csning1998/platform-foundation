package packerops

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func countDiskYAML(t *testing.T, dir string) int {
	t.Helper()
	count := 0
	err := filepath.WalkDir(filepath.Join("specs", dir), func(_ string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if !d.IsDir() && strings.HasSuffix(d.Name(), ".yaml") {
			count++
		}
		return nil
	})
	if err != nil {
		t.Fatalf("walk %s specs: %v", dir, err)
	}
	return count
}

func assertAllSynthesizedSpecsValid(t *testing.T, targets []string) {
	t.Helper()
	for _, target := range targets {
		spec, err := LoadEmbeddedSpec(target)
		if err != nil {
			t.Errorf("LoadEmbeddedSpec(%q): %v", target, err)
			continue
		}
		if !strings.HasPrefix(target, spec.OutputSubdir) {
			t.Errorf("target %q does not share prefix with OutputSubdir %q", target, spec.OutputSubdir)
		}
		if spec.VNCPortMin != 5900 || spec.VNCPortMax != 6000 {
			t.Errorf("spec(%q) VNC range = %d..%d, want 5900..6000", target, spec.VNCPortMin, spec.VNCPortMax)
		}
	}
}

func TestListAllEmbeddedBases_DiscoversAndValidatesAllSpecs(t *testing.T) {
	distroCount := countDiskYAML(t, "distros")
	serviceTplCount := countDiskYAML(t, "services")

	distros, err := ListEmbeddedSpecs(packerfactory.StageDistro)
	if err != nil {
		t.Fatalf("ListEmbeddedSpecs(distro): %v", err)
	}
	if len(distros) == 0 || len(distros) != distroCount {
		t.Fatalf("distro count = %d, want %d (>0): %v", len(distros), distroCount, distros)
	}

	services, err := ListEmbeddedSpecs(packerfactory.StageServices)
	if err != nil {
		t.Fatalf("ListEmbeddedSpecs(services): %v", err)
	}
	if wantSvc := distroCount * serviceTplCount; len(services) != wantSvc {
		t.Fatalf("services count = %d, want %d: %v", len(services), wantSvc, services)
	}

	all, err := ListAllEmbeddedBases()
	if err != nil {
		t.Fatalf("ListAllEmbeddedBases: %v", err)
	}
	if want := len(distros) + len(services); len(all) != want {
		t.Fatalf("all embedded bases count = %d, want %d: %v", len(all), want, all)
	}
	if !slices.IsSorted(all) {
		t.Errorf("ListAllEmbeddedBases() not sorted: %v", all)
	}
	assertAllSynthesizedSpecsValid(t, all)
}

func TestEmbeddedBaseExists_AndRejectsUnknownSpec(t *testing.T) {
	distros, err := ListEmbeddedSpecs(packerfactory.StageDistro)
	if err != nil || len(distros) == 0 {
		t.Fatalf("ListEmbeddedSpecs(distro) = %v, %v, want at least 1 distro", distros, err)
	}
	if !EmbeddedBaseExists(distros[0]) {
		t.Errorf("EmbeddedBaseExists(%q) = false, want true", distros[0])
	}
	if EmbeddedBaseExists("unknown-image") {
		t.Error("EmbeddedBaseExists(unknown-image) = true, want false")
	}
	if _, err := LoadEmbeddedSpec("unknown-image"); !errors.Is(err, ErrEmbeddedSpecNotFound) {
		t.Errorf("LoadEmbeddedSpec(unknown-image) error = %v, want ErrEmbeddedSpecNotFound", err)
	}

	matches, err := ResolveTargets("", "services/ubuntu-26.04")
	if err != nil || len(matches) == 0 {
		t.Fatalf("ResolveTargets(services/ubuntu-26.04) = %v, %v, want service targets", matches, err)
	}
	for _, m := range matches {
		if !strings.HasPrefix(m, "services/ubuntu-26.04/") {
			t.Errorf("unexpected target %q for prefix services/ubuntu-26.04", m)
		}
	}
}

func TestBuildEmbeddedSpec_RunsPackerUsingEmbeddedSpec(t *testing.T) {
	target := "services/ubuntu-26.04/vault-2.2.0"
	spec, err := LoadEmbeddedSpec(target)
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(%q): %v", target, err)
	}

	root := t.TempDir()
	mustMkdirAll(t, filepath.Join(root, "ansible", "playbooks"))
	mustWriteFile(t, filepath.Join(root, "ansible", "ansible.cfg"), "[defaults]\n")
	mustWriteFile(t, filepath.Join(root, "ansible", "playbooks", "provision_base_image.yaml"), "---\n")

	binDir := t.TempDir()
	fakePacker := "#!/bin/sh\nset -eu\n" +
		"if [ \"$1\" = \"build\" ]; then\n" +
		"  var_file=\"${2#-var-file=}\"\n" +
		"  out_dir=$(sed -n 's/.*\"output_directory\": \"\\([^\"]*\\)\".*/\\1/p' \"$var_file\")\n" +
		"  mkdir -p \"$out_dir\"\n" +
		"  printf 'fake-qcow2' > \"$out_dir/" + spec.VMName + "\"\n" +
		"fi\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(fakePacker), 0o755); err != nil {
		t.Fatalf("write fake packer: %v", err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	out := ui.New(discard{}, discard{})
	if err := BuildEmbeddedSpec(t.Context(), root, target, os.Environ(), out); err != nil {
		t.Fatalf("BuildEmbeddedSpec(%q): %v", target, err)
	}

	sumPath := filepath.Join(root, "packer", "output", filepath.FromSlash(spec.OutputSubdir), spec.VMName+".sha256")
	if _, err := os.Stat(sumPath); err != nil {
		t.Errorf("checksum missing at %s: %v", sumPath, err)
	}
}

func TestEmbeddedSpecs_InvalidInputsAndErrorPaths(t *testing.T) {
	for _, bad := range []string{"", "../bad", "/abs/path", "a\\b"} {
		if EmbeddedBaseExists(bad) {
			t.Errorf("EmbeddedBaseExists(%q) = true, want false", bad)
		}
		if _, err := LoadEmbeddedSpec(bad); !errors.Is(err, ErrEmbeddedSpecNotFound) {
			t.Errorf("LoadEmbeddedSpec(%q) error = %v, want ErrEmbeddedSpecNotFound", bad, err)
		}
	}

	if _, err := ListEmbeddedSpecs(packerfactory.Stage("unknown")); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("ListEmbeddedSpecs(unknown) error = %v, want ErrInvalidImageSpec", err)
	}

	out := ui.New(discard{}, discard{})
	if err := BuildEmbeddedSpec(t.Context(), t.TempDir(), "unknown-image", nil, out); !errors.Is(err, ErrEmbeddedSpecNotFound) {
		t.Errorf("BuildEmbeddedSpec(unknown-image) error = %v, want ErrEmbeddedSpecNotFound", err)
	}
	if _, err := ResolveTargets("", "../bad"); !errors.Is(err, ErrEmbeddedSpecNotFound) {
		t.Errorf("ResolveTargets(../bad) error = %v, want ErrEmbeddedSpecNotFound", err)
	}
	if _, err := ResolveTargets("", "services/nonexistent"); !errors.Is(err, ErrEmbeddedSpecNotFound) {
		t.Errorf("ResolveTargets(nonexistent) error = %v, want ErrEmbeddedSpecNotFound", err)
	}
}

func setupDiskSpecsWorkspace(t *testing.T, distroYAML, serviceYAML string) string {
	t.Helper()
	root := t.TempDir()
	base := filepath.Join(root, "tools", "platform", "internal", "packerops", "specs")
	mustMkdirAll(t, filepath.Join(base, "distros", "ubuntu"))
	mustMkdirAll(t, filepath.Join(base, "services", "baremetal"))
	mustWriteFile(t, filepath.Join(base, "distros", "ubuntu", "ubuntu-26.04.yaml"), distroYAML)
	mustWriteFile(t, filepath.Join(base, "services", "baremetal", "baremetal-pg.yaml"), serviceYAML)
	return root
}

func TestLoadCatalog_DiskSpecsOverrideAndSynthesizeVersionAndAllowlist(t *testing.T) {
	distroYAML := `---
name: ubuntu-26.04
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
  version: "26.04"
  iso_url: https://example.invalid/ubuntu.iso
  iso_checksum: sha256:abc
`
	serviceYAML := `---
env: baremetal
service: postgres
versions: ["18", "19"]
version_var: postgres_major_version
distros:
  - ubuntu
extra_vars:
  cluster_mode: primary
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
`
	root := setupDiskSpecsWorkspace(t, distroYAML, serviceYAML)
	for _, ver := range []string{"18", "19"} {
		target := "services/ubuntu-26.04/postgres-" + ver
		spec, err := LoadSpecFromRoot(root, target)
		if err != nil {
			t.Fatalf("LoadSpecFromRoot(%q): %v", target, err)
		}
		if spec.VMName != "postgres-"+ver+".qcow2" || spec.AnsibleGroup != "baremetal-postgres" {
			t.Errorf("synthesized spec = (%q, %q), want (postgres-%s.qcow2, baremetal-postgres)", spec.VMName, spec.AnsibleGroup, ver)
		}
		if spec.ExtraVars["postgres_major_version"] != ver || spec.ExtraVars["service_version"] != ver || spec.ExtraVars["cluster_mode"] != "primary" {
			t.Errorf("ExtraVars = %v, want postgres_major_version=%s, service_version=%s, cluster_mode=primary", spec.ExtraVars, ver, ver)
		}
	}

	matches, err := ResolveTargets(root, "services/ubuntu-26.04/")
	if err != nil || len(matches) != 2 {
		t.Errorf("ResolveTargets(trailing slash) = (%v, %v), want 2 postgres versions", matches, err)
	}

	// Non-matching allowlist skips the service.
	skippedRoot := setupDiskSpecsWorkspace(t, distroYAML, strings.Replace(serviceYAML, "  - ubuntu", "  - fedora", 1))
	if _, err := LoadSpecFromRoot(skippedRoot, "services/ubuntu-26.04/postgres-18"); !errors.Is(err, ErrEmbeddedSpecNotFound) {
		t.Errorf("LoadSpecFromRoot(filtered out) = %v, want ErrEmbeddedSpecNotFound", err)
	}
}

func TestLoadCatalog_RejectsInvalidSpecs(t *testing.T) {
	validDistro := `---
name: ubuntu-26.04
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
  version: "26.04"
  iso_url: https://example.invalid/ubuntu.iso
  iso_checksum: sha256:abc
`
	validSvc := `---
env: baremetal
service: vault
playbook: ansible/playbooks/provision_base_image.yaml
common_spec:
  cpus: 2
  memory: 4096
  disk_size: 20480
`
	cases := []struct {
		name   string
		distro string
		svc    string
	}{
		{"bad distro stage", strings.Replace(validDistro, "stage: distro", "stage: services\nsource_image: x.qcow2", 1), validSvc},
		{"bad distro yaml", ":\n  - [\n", validSvc},
		{"bad svc yaml", validDistro, ":\n  - [\n"},
		{"svc missing env", validDistro, strings.Replace(validSvc, "env: baremetal\n", "", 1)},
		{"svc zero cpus", validDistro, strings.Replace(validSvc, "cpus: 2", "cpus: 0", 1)},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			root := setupDiskSpecsWorkspace(t, c.distro, c.svc)
			if _, err := loadCatalog(root); !errors.Is(err, ErrInvalidImageSpec) {
				t.Errorf("loadCatalog(%s) = %v, want ErrInvalidImageSpec", c.name, err)
			}
		})
	}
}
