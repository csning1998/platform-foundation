package packerops

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func TestListAllEmbeddedBases_DiscoversAndValidatesAllSpecs(t *testing.T) {
	distros, err := ListEmbeddedSpecs(packerfactory.StageDistro)
	if err != nil {
		t.Fatalf("ListEmbeddedSpecs(distro): %v", err)
	}
	if len(distros) != 1 {
		t.Fatalf("distro spec count = %d, want 1: %v", len(distros), distros)
	}

	services, err := ListEmbeddedSpecs(packerfactory.StageServices)
	if err != nil {
		t.Fatalf("ListEmbeddedSpecs(services): %v", err)
	}
	if len(services) != 11 {
		t.Fatalf("services spec count = %d, want 11: %v", len(services), services)
	}

	all, err := ListAllEmbeddedBases()
	if err != nil {
		t.Fatalf("ListAllEmbeddedBases: %v", err)
	}
	if len(all) != 12 {
		t.Fatalf("all embedded bases count = %d, want 12: %v", len(all), all)
	}
	if !slices.IsSorted(all) {
		t.Errorf("ListAllEmbeddedBases() not sorted: %v", all)
	}

	seenVNCPorts := make(map[int]string, len(all))
	for _, name := range all {
		spec, err := LoadEmbeddedSpec(name)
		if err != nil {
			t.Errorf("LoadEmbeddedSpec(%q): %v", name, err)
			continue
		}
		if spec.Name != name {
			t.Errorf("spec.Name = %q, want %q", spec.Name, name)
		}
		if prev, dup := seenVNCPorts[spec.VNCPort]; dup {
			t.Errorf("duplicate vnc_port %d in %q and %q", spec.VNCPort, prev, name)
		}
		seenVNCPorts[spec.VNCPort] = name
	}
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
}

func TestBuildEmbeddedSpec_RunsPackerUsingEmbeddedSpec(t *testing.T) {
	services, err := ListEmbeddedSpecs(packerfactory.StageServices)
	if err != nil || len(services) == 0 {
		t.Fatalf("ListEmbeddedSpecs(services) = %v, %v, want at least 1 service", services, err)
	}
	target := services[0]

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
		"  printf 'fake-qcow2' > \"$out_dir/" + target + ".qcow2\"\n" +
		"fi\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(fakePacker), 0o755); err != nil {
		t.Fatalf("write fake packer: %v", err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	out := ui.New(discard{}, discard{})
	if err := BuildEmbeddedSpec(t.Context(), root, target, os.Environ(), out); err != nil {
		t.Fatalf("BuildEmbeddedSpec(%q): %v", target, err)
	}

	sumPath := filepath.Join(root, "packer", "output", target, target+".qcow2.sha256")
	if _, err := os.Stat(sumPath); err != nil {
		t.Errorf("checksum missing at %s: %v", sumPath, err)
	}
}

func TestEmbeddedSpecs_InvalidInputsAndErrorPaths(t *testing.T) {
	for _, bad := range []string{"", "../bad", "a/b", "a\\b"} {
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
}
