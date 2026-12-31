package packerfactory

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func assertRenderedTemplates(t *testing.T, dir string, wantInFile, absentInFile map[string][]string) {
	t.Helper()
	for _, rel := range []string{filepath.Join("http", "user-data"), filepath.Join("http", "meta-data")} {
		info, err := os.Stat(filepath.Join(dir, rel))
		if err != nil || info.Size() == 0 {
			t.Errorf("materialized %s = (%v, %v), want non-empty file", rel, info, err)
		}
	}
	assertFileSubstrings(t, dir, wantInFile, true)
	assertFileSubstrings(t, dir, absentInFile, false)
}

func assertFileSubstrings(t *testing.T, dir string, expected map[string][]string, wantPresent bool) {
	t.Helper()
	for file, subs := range expected {
		raw, err := os.ReadFile(filepath.Join(dir, file))
		if err != nil {
			t.Fatalf("read %s: %v", file, err)
		}
		assertMatches(t, file, string(raw), subs, wantPresent)
	}
}

func assertMatches(t *testing.T, file, content string, subs []string, wantPresent bool) {
	t.Helper()
	for _, sub := range subs {
		if strings.Contains(content, sub) != wantPresent {
			t.Errorf("%s contains(%q) = %v, want %v", file, sub, !wantPresent, wantPresent)
		}
	}
}

func TestMaterializeTemplates_RendersTemplatesForEachStage(t *testing.T) {
	cases := []struct {
		name        string
		spec        ImageSpec
		wantInFile  map[string][]string
		absentInHCL map[string][]string
	}{
		{
			name: "distro",
			spec: ImageSpec{
				Name:     "example-distro",
				Stage:    StageDistro,
				VNCPort:  5990,
				Playbook: "ansible/playbooks/provision_base_image.yaml",
				Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:       OSSpec{Distro: "ubuntu", Version: "24", ISOURL: "https://example.invalid/ubuntu-24.iso", ISOChecksum: "sha256:abc"},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl":    {"boot_command", "http_directory"},
				"build.pkr.hcl":     {"apt-get dist-upgrade", "{{ .Vars }}"},
				"variables.pkr.hcl": {"iso_url"},
			},
			absentInHCL: map[string][]string{
				"source.pkr.hcl":    {"disk_image   = true"},
				"variables.pkr.hcl": {"source_image"},
			},
		},
		{
			name: "services",
			spec: ImageSpec{
				Name:        "example-service",
				Stage:       StageServices,
				VNCPort:     5993,
				SourceImage: "../output/example-distro/example-distro.qcow2",
				Playbook:    "ansible/playbooks/provision_base_image.yaml",
				ExtraVars:   map[string]string{"example_flag": "enabled"},
				Common:      HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:          OSSpec{Distro: "ubuntu", Version: "24"},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl":    {"disk_image   = true"},
				"build.pkr.hcl":     {"var.extra_vars"},
				"variables.pkr.hcl": {"source_image"},
			},
			absentInHCL: map[string][]string{
				"source.pkr.hcl": {"boot_command"},
				"build.pkr.hcl":  {"apt-get dist-upgrade"},
			},
		},
	}

	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			dir := t.TempDir()
			if err := MaterializeTemplates(c.spec, dir); err != nil {
				t.Fatalf("MaterializeTemplates(%s): %v", c.name, err)
			}
			assertRenderedTemplates(t, dir, c.wantInFile, c.absentInHCL)
		})
	}
}

func TestMaterializeTemplates_RejectsUnsupportedStage(t *testing.T) {
	if err := MaterializeTemplates(ImageSpec{Stage: Stage("unknown")}, t.TempDir()); !errors.Is(err, ErrInvalidImageSpec) {
		t.Fatalf("MaterializeTemplates(unknown) error = %v, want ErrInvalidImageSpec", err)
	}
	fileTarget := filepath.Join(t.TempDir(), "not-a-dir")
	if err := os.WriteFile(fileTarget, []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := MaterializeTemplates(ImageSpec{Stage: StageDistro}, fileTarget); err == nil {
		t.Fatal("MaterializeTemplates(file target) = nil, want error")
	}
}

func assertTemplateAssetPresence(t *testing.T, dir string, wantFiles, absentFiles []string) {
	t.Helper()
	for _, rel := range wantFiles {
		if _, err := os.Stat(filepath.Join(dir, rel)); err != nil {
			t.Errorf("expected materialized %s: %v", rel, err)
		}
	}
	for _, rel := range absentFiles {
		if _, err := os.Stat(filepath.Join(dir, rel)); !os.IsNotExist(err) {
			t.Errorf("unexpected materialized %s", rel)
		}
	}
}

func TestMaterializeTemplates_DispatchesByDistroAndUsesNeutralSource(t *testing.T) {
	cases := []struct {
		name         string
		spec         ImageSpec
		wantInFile   map[string][]string
		absentInFile map[string][]string
		wantFiles    []string
		absentFiles  []string
	}{
		{
			name: "apt distro",
			spec: ImageSpec{
				Name:     "example-ubuntu",
				Stage:    StageDistro,
				VNCPort:  5990,
				Playbook: "ansible/playbooks/provision_base_image.yaml",
				Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:       OSSpec{Distro: "ubuntu", Version: "26", ISOURL: "https://example.invalid/ubuntu-26.iso", ISOChecksum: "sha256:abc"},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "guest"`, "autoinstall ds=nocloud;", "http/user-data"},
				"build.pkr.hcl":  {`source.qemu.guest`, "apt-get dist-upgrade"},
			},
			absentInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "ubuntu"`},
				"build.pkr.hcl":  {`source.qemu.ubuntu`, "dnf upgrade"},
			},
		},
		{
			name: "dnf distro",
			spec: ImageSpec{
				Name:     "example-fedora",
				Stage:    StageDistro,
				VNCPort:  5987,
				Playbook: "ansible/playbooks/provision_base_image.yaml",
				Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:       OSSpec{Distro: "fedora", Version: "44", ISOURL: "https://example.invalid/fedora-44.iso", ISOChecksum: "sha256:def"},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "guest"`},
				"build.pkr.hcl":  {`source.qemu.guest`, "dnf upgrade -y"},
			},
			absentInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "ubuntu"`, "autoinstall ds=nocloud;", "http/user-data"},
				"build.pkr.hcl":  {`source.qemu.ubuntu`, "apt-get dist-upgrade"},
			},
		},
		{
			name: "dnf services",
			spec: ImageSpec{
				Name:        "example-fedora-service",
				Stage:       StageServices,
				VNCPort:     5986,
				SourceImage: "packer/output/example-fedora/example-fedora.qcow2",
				Playbook:    "ansible/playbooks/provision_base_image.yaml",
				Common:      HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:          OSSpec{Distro: "fedora", Version: "44"},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "guest"`, "disk_image   = true"},
				"build.pkr.hcl":  {`source.qemu.guest`},
			},
			absentInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "ubuntu"`, "autoinstall ds=nocloud;"},
				"build.pkr.hcl":  {`source.qemu.ubuntu`, "apt-get dist-upgrade", "dnf upgrade"},
			},
		},
		{
			name: "rocky cloud disk_image distro",
			spec: ImageSpec{
				Name:     "example-rocky",
				Stage:    StageDistro,
				VNCPort:  5988,
				Playbook: "ansible/playbooks/provision_base_image.yaml",
				Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS: OSSpec{
					Distro:      "rocky",
					Version:     "9.9",
					DiskImage:   true,
					ISOURL:      "https://example.invalid/rocky-9.qcow2",
					ISOChecksum: "sha256:1234",
				},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl":    {`source "qemu" "guest"`, "disk_image   = true", "cloud-init/user-data"},
				"build.pkr.hcl":     {`source.qemu.guest`, "dnf upgrade -y"},
				"variables.pkr.hcl": {"disk_image   = optional(bool, false)"},
			},
			absentInFile: map[string][]string{
				"source.pkr.hcl": {"boot_command", "http_directory", "autoinstall ds=nocloud;", "http/user-data"},
				"build.pkr.hcl":  {"apt-get dist-upgrade"},
			},
			wantFiles:   []string{filepath.Join("cloud-init", "user-data")},
			absentFiles: []string{filepath.Join("http", "user-data")},
		},
		{
			name: "rhel stays distinct from rocky cloud image",
			spec: ImageSpec{
				Name:     "example-rhel",
				Stage:    StageDistro,
				VNCPort:  5989,
				Playbook: "ansible/playbooks/provision_base_image.yaml",
				Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:       OSSpec{Distro: "rhel", Version: "9", ISOURL: "https://example.invalid/rhel-9.iso", ISOChecksum: "sha256:5678"},
			},
			wantInFile: map[string][]string{
				"source.pkr.hcl": {`source "qemu" "guest"`},
				"build.pkr.hcl":  {`source.qemu.guest`, "dnf upgrade -y"},
			},
			absentInFile: map[string][]string{
				"source.pkr.hcl": {"disk_image   = true", "cloud-init/user-data", "http/user-data"},
				"build.pkr.hcl":  {"apt-get dist-upgrade"},
			},
		},
	}

	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			dir := t.TempDir()
			if err := MaterializeTemplates(c.spec, dir); err != nil {
				t.Fatalf("MaterializeTemplates(%s): %v", c.name, err)
			}
			assertFileSubstrings(t, dir, c.wantInFile, true)
			assertFileSubstrings(t, dir, c.absentInFile, false)
			assertTemplateAssetPresence(t, dir, c.wantFiles, c.absentFiles)
		})
	}

	t.Run("unsupported distro fails closed", func(t *testing.T) {
		unsupported := ImageSpec{
			Name:     "example-unsupported",
			Stage:    StageDistro,
			VNCPort:  5985,
			Playbook: "ansible/playbooks/provision_base_image.yaml",
			Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
			OS:       OSSpec{Distro: "archlinux", Version: "rolling", ISOURL: "https://example.invalid/arch.iso", ISOChecksum: "sha256:000"},
		}
		if err := MaterializeTemplates(unsupported, t.TempDir()); !errors.Is(err, ErrInvalidImageSpec) {
			t.Errorf("MaterializeTemplates(archlinux) error = %v, want ErrInvalidImageSpec", err)
		}
	})
}

func TestMaterializeTemplates_PassesRolePrefixedExtraVars(t *testing.T) {
	wantInFile := map[string][]string{
		"build.pkr.hcl": {
			"foundation_image_finalization_expected_hostname=${local.final_hostname}",
			"foundation_image_finalization_public_key_file=${var.ssh_public_key_path}",
			"foundation_image_finalization_ssh_user=${local.ssh_username}",
			"base_kubernetes_microk8s_ssh_user=${local.ssh_username}",
			"utilities_ssh_user=${local.ssh_username}",
		},
	}
	absentInFile := map[string][]string{
		"build.pkr.hcl": {
			`"expected_hostname=`,
			`"public_key_file=`,
			`"ssh_user=`,
		},
	}
	cases := []struct {
		name string
		spec ImageSpec
	}{
		{
			name: "distro",
			spec: ImageSpec{
				Name:     "example-distro",
				Stage:    StageDistro,
				VNCPort:  5990,
				Playbook: "ansible/playbooks/provision_base_image.yaml",
				Common:   HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:       OSSpec{Distro: "ubuntu", Version: "24", ISOURL: "https://example.invalid/ubuntu-24.iso", ISOChecksum: "sha256:abc"},
			},
		},
		{
			name: "services",
			spec: ImageSpec{
				Name:        "example-service",
				Stage:       StageServices,
				VNCPort:     5993,
				SourceImage: "../output/example-distro/example-distro.qcow2",
				Playbook:    "ansible/playbooks/provision_base_image.yaml",
				Common:      HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
				OS:          OSSpec{Distro: "ubuntu", Version: "24"},
			},
		},
	}

	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			dir := t.TempDir()
			if err := MaterializeTemplates(c.spec, dir); err != nil {
				t.Fatalf("MaterializeTemplates(%s): %v", c.name, err)
			}
			assertFileSubstrings(t, dir, wantInFile, true)
			assertFileSubstrings(t, dir, absentInFile, false)
		})
	}
}
