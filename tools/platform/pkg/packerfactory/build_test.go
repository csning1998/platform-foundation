package packerfactory

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type noopLogger struct{}

func (noopLogger) Print(Level, string) {}
func (noopLogger) PrintDivider(string) {}

type fakePackerRecords struct {
	logPath string
	workDir string
	tmpDir  string
	outDir  string
}

func prepareFakeBuildWorkspace(t *testing.T) (root, specPath string) {
	t.Helper()
	root = t.TempDir()
	specPath = filepath.Join(root, "packer", "specs", "example-service.yaml")
	for _, dir := range []string{filepath.Dir(specPath), filepath.Join(root, "ansible", "playbooks")} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatalf("mkdir %s: %v", dir, err)
		}
	}
	for path, body := range map[string]string{
		specPath: serviceSpecBody(),
		filepath.Join(root, "ansible", "ansible.cfg"):                            "[defaults]\n",
		filepath.Join(root, "ansible", "playbooks", "provision_base_image.yaml"): "---\n",
	} {
		if err := os.WriteFile(path, []byte(body), 0o600); err != nil {
			t.Fatalf("write %s: %v", path, err)
		}
	}
	return root, specPath
}

func installFakePacker(t *testing.T) fakePackerRecords {
	t.Helper()
	binDir := t.TempDir()
	rec := fakePackerRecords{
		logPath: filepath.Join(t.TempDir(), "packer.log"),
		workDir: filepath.Join(t.TempDir(), "workdir"),
		tmpDir:  filepath.Join(t.TempDir(), "tmpdir"),
		outDir:  filepath.Join(t.TempDir(), "outdir"),
	}
	fakePacker := "#!/bin/sh\nset -eu\n" +
		"pwd > \"" + rec.workDir + "\"\n" +
		"echo \"$*\" >> \"" + rec.logPath + "\"\n" +
		"if [ \"$1\" = \"init\" ]; then\n" +
		"  printf '%s' \"$2\" > \"" + rec.tmpDir + "\"\n" +
		"fi\n" +
		"if [ \"$1\" = \"build\" ]; then\n" +
		"  var_file=\"${2#-var-file=}\"\n" +
		"  out_dir=$(sed -n 's/.*\"output_directory\": \"\\([^\"]*\\)\".*/\\1/p' \"$var_file\")\n" +
		"  printf '%s' \"$out_dir\" > \"" + rec.outDir + "\"\n" +
		"  mkdir -p \"$out_dir\"\n" +
		"  printf 'fake-qcow2' > \"$out_dir/example-service.qcow2\"\n" +
		"fi\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(fakePacker), 0o755); err != nil {
		t.Fatalf("write fake packer: %v", err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))
	return rec
}

func readTrimmedFile(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read %s: %v", path, err)
	}
	return strings.TrimSpace(string(b))
}

func assertBuildFromSpecArtifacts(t *testing.T, root string, rec fakePackerRecords) {
	t.Helper()
	wantWorkDir := filepath.Join(root, "packer", "output")
	if got := readTrimmedFile(t, rec.workDir); got != wantWorkDir {
		t.Errorf("packer workdir = %q, want %q (keeps QMP UNIX socket path under 108 bytes)", got, wantWorkDir)
	}
	if got := readTrimmedFile(t, rec.outDir); got != "example-service" {
		t.Errorf("output_directory = %q, want relative %q", got, "example-service")
	}
	tmpDir := readTrimmedFile(t, rec.tmpDir)
	if tmpDir == "" || tmpDir == "." {
		t.Fatalf("init template dir = %q, want materialized temp dir path", tmpDir)
	}
	if _, err := os.Stat(tmpDir); !os.IsNotExist(err) {
		t.Errorf("temporary template dir %s still exists after BuildFromSpec", tmpDir)
	}
	logText := readTrimmedFile(t, rec.logPath)
	if !strings.Contains(logText, "init "+tmpDir) || !strings.Contains(logText, "build -var-file=") {
		t.Errorf("packer log = %q, want 'init <tmpDir>' and 'build -var-file=...'", logText)
	}
	sumPath := filepath.Join(root, "packer", "output", "example-service", "example-service.qcow2.sha256")
	if _, err := os.Stat(sumPath); err != nil {
		t.Errorf("checksum missing at %s: %v", sumPath, err)
	}
}

func TestBuildFromSpec_RunsPackerInTempDirGeneratesChecksumAndCleansUp(t *testing.T) {
	root, specPath := prepareFakeBuildWorkspace(t)
	rec := installFakePacker(t)

	if err := BuildFromSpec(t.Context(), root, specPath, os.Environ(), noopLogger{}); err != nil {
		t.Fatalf("BuildFromSpec: %v", err)
	}

	assertBuildFromSpecArtifacts(t, root, rec)
}

func serviceSpecBody() string {
	return validServiceSpecYAML
}

func TestBuildSpec_ErrorPaths(t *testing.T) {
	if err := BuildSpec(t.Context(), t.TempDir(), ImageSpec{}, nil, noopLogger{}); !errors.Is(err, ErrInvalidImageSpec) {
		t.Fatalf("BuildSpec(empty) error = %v, want ErrInvalidImageSpec", err)
	}
	if err := BuildFromSpec(t.Context(), t.TempDir(), filepath.Join(t.TempDir(), "missing.yaml"), nil, noopLogger{}); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("BuildFromSpec(missing) error = %v, want os.ErrNotExist", err)
	}

	spec, err := LoadImageSpecBytes([]byte(validDistroSpecYAML), "example-distro.yaml")
	if err != nil {
		t.Fatal(err)
	}
	binDir := t.TempDir()
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte("#!/bin/sh\nexit 1\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))
	if err := BuildSpec(t.Context(), t.TempDir(), spec, os.Environ(), noopLogger{}); err == nil || !strings.Contains(err.Error(), "packer init") {
		t.Fatalf("BuildSpec(failing packer) = %v, want packer init error", err)
	}
}

func TestGenerateQcow2Checksum_EdgeAndErrorCases(t *testing.T) {
	if err := generateQcow2Checksum(filepath.Join(t.TempDir(), "missing"), "", noopLogger{}); err != nil {
		t.Fatalf("missing outputDir = %v, want nil", err)
	}
	emptyDir := t.TempDir()
	if err := generateQcow2Checksum(emptyDir, "", noopLogger{}); err != nil {
		t.Fatalf("empty outputDir = %v, want nil", err)
	}

	if os.Geteuid() == 0 {
		return
	}
	unreadableDir := t.TempDir()
	imgPath := filepath.Join(unreadableDir, "img.qcow2")
	if err := os.WriteFile(imgPath, []byte("qcow2"), 0o000); err != nil {
		t.Fatal(err)
	}
	if err := generateQcow2Checksum(unreadableDir, "", noopLogger{}); err == nil {
		t.Fatal("unreadable qcow2 = nil, want open error")
	}

	roDir := t.TempDir()
	if err := os.WriteFile(filepath.Join(roDir, "img.qcow2"), []byte("qcow2"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(roDir, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(roDir, 0o700) })
	if err := generateQcow2Checksum(roDir, "", noopLogger{}); err == nil {
		t.Fatal("read-only outputDir = nil, want write checksum error")
	}
}

func TestBuildSpec_OutputDirAndTemplateDirErrors(t *testing.T) {
	spec, err := LoadImageSpecBytes([]byte(validDistroSpecYAML), "example-distro.yaml")
	if err != nil {
		t.Fatal(err)
	}

	blockedRoot := t.TempDir()
	if err := os.WriteFile(filepath.Join(blockedRoot, "packer"), []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := BuildSpec(t.Context(), blockedRoot, spec, nil, noopLogger{}); err == nil || !strings.Contains(err.Error(), "create output dir") {
		t.Errorf("BuildSpec with blocked packer dir = %v, want create output dir error", err)
	}

	blockedTarget := t.TempDir()
	if err := os.WriteFile(filepath.Join(blockedTarget, "http"), []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := MaterializeTemplates(spec, blockedTarget); err == nil {
		t.Error("MaterializeTemplates with blocked http dir = nil, want error")
	}
}

func TestBuildSpec_StagesAndMovesArtifactPreservingSiblings(t *testing.T) {
	root := t.TempDir()
	for _, dir := range []string{
		filepath.Join(root, "ansible", "playbooks"),
		filepath.Join(root, "packer", "output", "services", "ubuntu-26.04"),
	} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(root, "ansible", "ansible.cfg"), []byte("[defaults]\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "ansible", "playbooks", "provision_base_image.yaml"), []byte("---\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	keepPath := filepath.Join(root, "packer", "output", "services", "ubuntu-26.04", "keep.qcow2")
	if err := os.WriteFile(keepPath, []byte("keep"), 0o600); err != nil {
		t.Fatal(err)
	}

	binDir := t.TempDir()
	fakePacker := "#!/bin/sh\nset -eu\n" +
		"if [ \"$1\" = \"build\" ]; then\n" +
		"  var_file=\"${2#-var-file=}\"\n" +
		"  out_dir=$(sed -n 's/.*\"output_directory\": \"\\([^\"]*\\)\".*/\\1/p' \"$var_file\")\n" +
		"  mkdir -p \"$out_dir\"\n" +
		"  printf 'fake-qcow2' > \"$out_dir/etcd.qcow2\"\n" +
		"fi\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(fakePacker), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	spec := ImageSpec{
		Name:         "ubuntu-26.04-etcd",
		Stage:        StageServices,
		VNCPortMin:   5900,
		VNCPortMax:   6000,
		OutputSubdir: "services/ubuntu-26.04",
		VMName:       "etcd.qcow2",
		AnsibleGroup: "baremetal-etcd",
		SourceImage:  "packer/output/distro/ubuntu-26.04/base.qcow2",
		Playbook:     "ansible/playbooks/provision_base_image.yaml",
		Common:       HardwareSpec{CPUs: 2, Memory: 4096, DiskSize: 20480},
		OS:           OSSpec{Distro: "ubuntu", Version: "26.04"},
	}
	if err := BuildSpec(t.Context(), root, spec, os.Environ(), noopLogger{}); err != nil {
		t.Fatalf("BuildSpec: %v", err)
	}
	for _, want := range []string{
		filepath.Join(root, "packer", "output", "services", "ubuntu-26.04", "etcd.qcow2"),
		filepath.Join(root, "packer", "output", "services", "ubuntu-26.04", "etcd.qcow2.sha256"),
		keepPath,
	} {
		if _, err := os.Stat(want); err != nil {
			t.Errorf("expected %s to exist: %v", want, err)
		}
	}
	stagingDir := filepath.Join(root, "packer", "output", "services", "ubuntu-26.04", ".build-ubuntu-26.04-etcd")
	if _, err := os.Stat(stagingDir); !os.IsNotExist(err) {
		t.Errorf("staging dir %s still exists after BuildSpec", stagingDir)
	}
}
