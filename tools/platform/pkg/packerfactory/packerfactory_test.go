package packerfactory

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	vaultapi "github.com/hashicorp/vault/api"
)

type noopLogger struct{}

func (noopLogger) Print(Level, string) {}
func (noopLogger) PrintDivider(string) {}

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

func TestClean_RemovesTargetOutputsAndSweepsCachePreservingISOs(t *testing.T) {
	outputRoot := t.TempDir()
	cacheDir := t.TempDir()
	for _, p := range []string{
		filepath.Join(outputRoot, "base-a"),
		filepath.Join(outputRoot, "base-b"),
	} {
		if err := os.MkdirAll(p, 0o755); err != nil {
			t.Fatalf("mkdir %s: %v", p, err)
		}
	}
	if err := os.WriteFile(filepath.Join(cacheDir, "keep.iso"), []byte("iso"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(cacheDir, "junk.txt"), []byte("junk"), 0o600); err != nil {
		t.Fatal(err)
	}

	if err := Clean(outputRoot, "base-a", nil, cacheDir, noopLogger{}); err != nil {
		t.Fatalf("Clean: %v", err)
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "base-a")); !os.IsNotExist(err) {
		t.Error("base-a output should have been removed")
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "base-b")); err != nil {
		t.Error("base-b output should have survived Clean")
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "keep.iso")); err != nil {
		t.Error(".iso entry must be preserved")
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "junk.txt")); !os.IsNotExist(err) {
		t.Error("junk.txt should have been swept")
	}
}

func TestReadGuestCredentialEnv_ReadsFieldsAndRedactsMissingFieldErrors(t *testing.T) {
	const kvPath = "example-owner/packer/guest-image"
	data := map[string]any{
		"ssh_username":        "user",
		"ssh_password":        "secret-value",
		"ssh_password_hash":   "hash",
		"ssh_public_key_path": "/key.pub",
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/v1/secret/data/"+kvPath {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"data": map[string]any{"data": data, "metadata": map[string]any{}}})
	}))
	defer srv.Close()

	cfg := vaultapi.DefaultConfig()
	cfg.Address = srv.URL
	client, err := vaultapi.NewClient(cfg)
	if err != nil {
		t.Fatalf("vaultapi.NewClient: %v", err)
	}
	client.SetToken("test-token")

	got, err := ReadGuestCredentialEnv(context.Background(), client, kvPath)
	if err != nil {
		t.Fatalf("ReadGuestCredentialEnv: %v", err)
	}
	want := "PKR_VAR_ssh_username=user\nPKR_VAR_ssh_password=secret-value\nPKR_VAR_ssh_password_hash=hash\nPKR_VAR_ssh_public_key_path=/key.pub"
	if strings.Join(got, "\n") != want {
		t.Errorf("ReadGuestCredentialEnv = %q, want %q", got, want)
	}

	delete(data, "ssh_password_hash")
	_, err = ReadGuestCredentialEnv(context.Background(), client, kvPath)
	if !errors.Is(err, ErrGuestCredentialMissing) || !strings.Contains(err.Error(), "ssh_password_hash") {
		t.Fatalf("ReadGuestCredentialEnv missing field error = %v, want ErrGuestCredentialMissing naming ssh_password_hash", err)
	}
	if strings.Contains(err.Error(), "secret-value") {
		t.Errorf("ReadGuestCredentialEnv error %q leaked credential value", err)
	}

	_, err = ReadGuestCredentialEnv(context.Background(), client, "nonexistent/path")
	if err == nil {
		t.Fatal("ReadGuestCredentialEnv on 404 path = nil, want error")
	}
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

func TestClean_HandlesAllTargetsAndEmptyBases(t *testing.T) {
	outputRoot := t.TempDir()
	for _, b := range []string{"base-a", "base-b", "keep-c"} {
		if err := os.MkdirAll(filepath.Join(outputRoot, b), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if err := Clean(outputRoot, "all", nil, "", noopLogger{}); err != nil {
		t.Fatalf("Clean(all, nil): %v", err)
	}
	if err := Clean(outputRoot, "all", []string{"base-a", "base-b"}, "", noopLogger{}); err != nil {
		t.Fatalf("Clean(all, bases): %v", err)
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "base-a")); !os.IsNotExist(err) {
		t.Error("base-a should have been removed")
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "keep-c")); err != nil {
		t.Error("keep-c should have survived Clean(all)")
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

func TestSweepHostCache_LogsWhenEntryUnremovable(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("skipping read-only directory test when running as root")
	}
	cacheDir := t.TempDir()
	locked := filepath.Join(cacheDir, "locked")
	if err := os.MkdirAll(locked, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(locked, "inside"), []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(cacheDir, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(cacheDir, 0o700) })

	sweepHostCache(cacheDir, noopLogger{})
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

func TestClean_RejectsPathTraversalTargets(t *testing.T) {
	parent := t.TempDir()
	outputRoot := filepath.Join(parent, "output")
	validDir := filepath.Join(outputRoot, "valid-base")
	if err := os.MkdirAll(validDir, 0o755); err != nil {
		t.Fatal(err)
	}
	keepFile := filepath.Join(parent, "keep.txt")
	if err := os.WriteFile(keepFile, []byte("keep"), 0o600); err != nil {
		t.Fatal(err)
	}

	for _, tc := range []string{"", ".", "..", "../keep.txt", "a/b", `a\b`} {
		t.Run("target_"+tc, func(t *testing.T) {
			if err := Clean(outputRoot, tc, nil, "", noopLogger{}); err == nil {
				t.Errorf("Clean(%q) = nil, want invalid target error", tc)
			}
		})
	}
	t.Run("all_with_traversal_preserves_valid_base", func(t *testing.T) {
		if err := Clean(outputRoot, "all", []string{"valid-base", "../keep.txt"}, "", noopLogger{}); err == nil {
			t.Error("Clean(all, [valid-base ../keep.txt]) = nil, want invalid target error")
		}
		if _, err := os.Stat(validDir); err != nil {
			t.Errorf("valid-base was deleted before rejecting invalid sibling target: %v", err)
		}
	})
	if _, err := os.Stat(keepFile); err != nil {
		t.Fatalf("sentinel file removed on invalid Clean: %v", err)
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

func TestMaterializeTemplates_DispatchesByDistroAndUsesNeutralSource(t *testing.T) {
	cases := []struct {
		name         string
		spec         ImageSpec
		wantInFile   map[string][]string
		absentInFile map[string][]string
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
			if c.name == "rocky cloud disk_image distro" {
				if _, err := os.Stat(filepath.Join(dir, "cloud-init", "user-data")); err != nil {
					t.Errorf("expected materialized cloud-init/user-data for rocky: %v", err)
				}
				if _, err := os.Stat(filepath.Join(dir, "http", "user-data")); !os.IsNotExist(err) {
					t.Errorf("unexpected Ubuntu http/user-data in rocky materialized dir")
				}
			}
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

func TestCleanArtifact_RemovesOnlyTargetAndRejectsInvalidPaths(t *testing.T) {
	outputRoot := t.TempDir()
	svcDir := filepath.Join(outputRoot, "services", "ubuntu-26.04")
	if err := os.MkdirAll(svcDir, 0o755); err != nil {
		t.Fatal(err)
	}
	targetImg := filepath.Join(svcDir, "etcd.qcow2")
	targetSum := filepath.Join(svcDir, "etcd.qcow2.sha256")
	siblingImg := filepath.Join(svcDir, "vault.qcow2")
	for _, p := range []string{targetImg, targetSum, siblingImg} {
		if err := os.WriteFile(p, []byte("x"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	if err := CleanArtifact(outputRoot, "services/ubuntu-26.04", "etcd.qcow2", "", noopLogger{}); err != nil {
		t.Fatalf("CleanArtifact: %v", err)
	}
	if _, err := os.Stat(targetImg); !os.IsNotExist(err) {
		t.Errorf("target %s should be removed", targetImg)
	}
	if _, err := os.Stat(targetSum); !os.IsNotExist(err) {
		t.Errorf("target checksum %s should be removed", targetSum)
	}
	if _, err := os.Stat(siblingImg); err != nil {
		t.Errorf("sibling %s must be preserved: %v", siblingImg, err)
	}
	if err := CleanArtifact(outputRoot, "../bad", "etcd.qcow2", "", noopLogger{}); err == nil {
		t.Error("CleanArtifact(../bad) = nil, want error")
	}
	if err := CleanArtifact(outputRoot, "services/ubuntu-26.04", "../etcd.qcow2", "", noopLogger{}); err == nil {
		t.Error("CleanArtifact(../etcd.qcow2) = nil, want error")
	}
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
