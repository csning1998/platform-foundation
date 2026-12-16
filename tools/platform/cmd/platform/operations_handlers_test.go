package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"math/big"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"gitlab.com/csning1998-lab/terraform/terraform-provider-sshclient/sshops"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/clusterops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/packerops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/vaultops"
)

func generateTestCACert(t *testing.T, targetPath string) {
	t.Helper()
	caKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	caTemplate := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "TestCA"},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(time.Hour),
		KeyUsage:              x509.KeyUsageCertSign,
		BasicConstraintsValid: true,
		IsCA:                  true,
	}
	caDER, err := x509.CreateCertificate(rand.Reader, caTemplate, caTemplate, &caKey.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Dir(targetPath), 0o755); err != nil {
		t.Fatal(err)
	}
	f, err := os.Create(targetPath)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = f.Close() }()
	if err := pem.Encode(f, &pem.Block{Type: "CERTIFICATE", Bytes: caDER}); err != nil {
		t.Fatal(err)
	}
}

func TestSSHLogger_PrintsEveryLevel(t *testing.T) {
	var out, errOut bytes.Buffer
	l := sshLogger{p: ui.New(&out, &errOut)}
	cases := []struct {
		name  string
		level sshops.Level
	}{
		{"step", sshops.Step},
		{"task", sshops.Task},
		{"warn", sshops.Warn},
		{"error", sshops.Error},
		{"ok", sshops.OK},
		{"info default", sshops.Info},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			out.Reset()
			errOut.Reset()
			l.Print(c.level, "msg")
			got := out.String() + errOut.String()
			if !strings.Contains(got, "msg") {
				t.Errorf("Print(%s) output = %q, want it to contain msg", c.name, got)
			}
		})
	}
	out.Reset()
	l.PrintDivider("=")
	if !strings.Contains(out.String(), "=") {
		t.Errorf("PrintDivider output = %q, want '='", out.String())
	}
}

func TestReportVaultStatus_FailsWhenUnreachable(t *testing.T) {
	t.Setenv("VAULT_ADDR", "")
	a, _ := newOperationsApp(t, "")
	if err := a.reportVaultStatus(context.Background()); err == nil {
		t.Fatal("reportVaultStatus on unreachable vault: want error, got nil")
	}
}

func TestReportVaultStatus_SucceedsWhenReachable(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/sys/seal-status", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]interface{}{"initialized": true, "sealed": false})
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()

	a, _ := newOperationsApp(t, "")
	a.bastionVaultAddr = srv.URL
	caCertPath := filepath.Join(a.root, "vault", "tls", "ca.pem")
	generateTestCACert(t, caCertPath)
	t.Setenv("VAULT_CACERT", caCertPath)
	t.Setenv("VAULT_CLIENT_CERT", "")
	t.Setenv("VAULT_CLIENT_KEY", "")
	if err := a.reportVaultStatus(context.Background()); err != nil {
		t.Fatalf("reportVaultStatus on reachable vault: %v", err)
	}
}

func TestUnsealDownstreamVault_RequiresTheProxyEnvironment(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	t.Setenv("VAULT_ADDR", "")
	err := a.unsealDownstreamVault(context.Background())
	if !errors.Is(err, vaultops.ErrProxyEnvironmentMissing) {
		t.Fatalf("unsealDownstreamVault = %v, want ErrProxyEnvironmentMissing", err)
	}
}

func TestGenerateSSHKey_WritesKeyPathIntoEnv(t *testing.T) {
	a, out := newOperationsApp(t, "")
	if err := a.generateSSHKey("id_test", false); err != nil {
		t.Fatalf("generateSSHKey: %v", err)
	}
	want := filepath.Join(a.home, ".ssh", "id_test")
	if got := a.env.Get(config.KeySSHPrivateKey); got != want {
		t.Errorf("SSH_PRIVATE_KEY = %q, want %q", got, want)
	}
	if _, err := os.Stat(want); err != nil {
		t.Errorf("private key missing: %v", err)
	}
	if !strings.Contains(out.String(), "ssh_private_key_path") {
		t.Errorf("output = %q, want terraform path hint", out.String())
	}
}

func TestGenerateSSHKey_RejectsInvalidName(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	err := a.generateSSHKey("..", false)
	if err == nil {
		t.Fatal("generateSSHKey(\"..\"): want error, got nil")
	}
}

func TestGenerateSSHKey_FailsOnReadOnlyEnv(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("skipping read-only directory test when running as root")
	}
	a, _ := newOperationsApp(t, "")
	a.home = t.TempDir()
	if err := os.Chmod(a.root, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(a.root, 0o700) })
	if err := a.generateSSHKey("id_test", false); err == nil {
		t.Fatal("generateSSHKey: want Save error on read-only root, got nil")
	}
}

func TestVerifySSHConnectivity_FailsWithDummyKey(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	keyPath := filepath.Join(a.home, "dummy-key")
	if err := os.WriteFile(keyPath, []byte("not-a-real-key"), 0o600); err != nil {
		t.Fatal(err)
	}
	a.env.Set(config.KeySSHPrivateKey, keyPath)
	err := a.verifySSHConnectivity()
	if err == nil {
		t.Fatal("verifySSHConnectivity with dummy key: want verify error, got nil")
	}
}

func TestVerifyEnvironment_ReportsToolStatus(t *testing.T) {
	a, out := newOperationsApp(t, "")
	err := a.verifyEnvironment()
	if !strings.Contains(out.String(), "Checking") {
		t.Errorf("output = %q, want Checking group headers", out.String())
	}
	if err != nil && !strings.Contains(err.Error(), "verification failed: missing required tools:") {
		t.Fatalf("verifyEnvironment: %v", err)
	}
}

func TestRunHypervisorPlaybook_FailsWhenAnsibleDirMissing(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	err := a.runHypervisorPlaybook(context.Background())
	if err == nil || !strings.Contains(err.Error(), "create temporary inventory") {
		t.Fatalf("runHypervisorPlaybook missing ansibleDir = %v, want create temporary inventory", err)
	}
}

func TestRunHypervisorPlaybook_FailsWhenPlaybookMissing(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	if err := os.MkdirAll(a.ansibleDir, 0o755); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	err := a.runHypervisorPlaybook(ctx)
	if err == nil || !strings.Contains(err.Error(), "ansible-playbook") {
		t.Fatalf("runHypervisorPlaybook missing playbook = %v, want ansible-playbook error", err)
	}
}

func TestBuildPackerImage_RunsCleanThenBuildForKnownBase(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	if err := os.MkdirAll(filepath.Join(a.packerDir, "distro"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(a.packerDir, "distro", "ubuntu-24.pkrvars.hcl"), nil, 0o644); err != nil {
		t.Fatal(err)
	}
	err := a.buildPackerImage(context.Background(), "ubuntu-24")
	if err == nil {
		t.Fatal("buildPackerImage(ubuntu-24): want packer error, got nil")
	}
}

func TestVaultStatusCommand_ExecutesReportVaultStatus(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/sys/seal-status", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]interface{}{"initialized": true, "sealed": false})
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()

	a, _ := newOperationsApp(t, "")
	a.bastionVaultAddr = srv.URL
	caCertPath := filepath.Join(a.root, "vault", "tls", "ca.pem")
	generateTestCACert(t, caCertPath)
	t.Setenv("VAULT_CACERT", caCertPath)
	t.Setenv("VAULT_CLIENT_CERT", "")
	t.Setenv("VAULT_CLIENT_KEY", "")
	cmd := a.vaultCmd()
	cmd.SetArgs([]string{"status"})
	cmd.SetOut(io.Discard)
	cmd.SetErr(io.Discard)
	if err := cmd.Execute(); err != nil {
		t.Fatalf("vault status: %v", err)
	}

	t.Setenv("VAULT_ADDR", "")
	unreachableApp, _ := newOperationsApp(t, "")
	unreachableCmd := unreachableApp.vaultCmd()
	unreachableCmd.SetArgs([]string{"status"})
	unreachableCmd.SetOut(io.Discard)
	unreachableCmd.SetErr(io.Discard)
	if err := unreachableCmd.Execute(); err == nil {
		t.Fatal("vault status on unreachable vault: want error, got nil")
	}
}

func TestVaultUnsealDownstreamCommand_RequiresTheLayerInventory(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	for _, key := range []string{"VAULT_ADDR", "VAULT_CACERT", "VAULT_TOKEN", "VAULT_CLIENT_CERT", "VAULT_CLIENT_KEY"} {
		t.Setenv(key, "example")
	}
	t.Setenv("GITLAB_TERRAFORM_STATE_BASE", testStateBase)
	cmd := a.vaultCmd()
	cmd.SetArgs([]string{"unseal-downstream"})
	cmd.SetOut(io.Discard)
	cmd.SetErr(io.Discard)
	err := cmd.Execute()
	if !errors.Is(err, vaultops.ErrDownstreamInventoryMissing) {
		t.Fatalf("vault unseal-downstream = %v, want ErrDownstreamInventoryMissing", err)
	}
}

func TestPackerPurgeAllCommand_ExecutesPurgeAll(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	cmd := a.packerCmd()
	cmd.SetArgs([]string{"purge-all"})
	cmd.SetOut(io.Discard)
	cmd.SetErr(io.Discard)
	if err := cmd.Execute(); err != nil {
		t.Fatalf("packer purge-all: %v", err)
	}
}

func TestStrategySwitchCommand_TogglesStrategy(t *testing.T) {
	a, _ := newOperationsApp(t, "")
	a.env.Set(config.KeyEnvironmentStrategy, config.StrategyNative)
	cmd := a.strategyCmd()
	cmd.SetArgs([]string{"switch"})
	cmd.SetOut(io.Discard)
	cmd.SetErr(io.Discard)
	if err := cmd.Execute(); err != nil {
		t.Fatalf("strategy switch: %v", err)
	}
	if got := a.env.Get(config.KeyEnvironmentStrategy); got != config.StrategyContainer {
		t.Errorf("strategy = %q, want %q", got, config.StrategyContainer)
	}
}

func setTestVaultProxyEnv(t *testing.T, server *httptest.Server) {
	t.Helper()
	dir := t.TempDir()
	caFile := filepath.Join(dir, "ca.pem")
	caBytes := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw})
	if err := os.WriteFile(caFile, caBytes, 0o600); err != nil {
		t.Fatalf("write ca.pem: %v", err)
	}
	certFile, keyFile := writeClientCertificate(t, dir)
	t.Setenv("VAULT_ADDR", server.URL)
	t.Setenv("VAULT_TOKEN", "s.test-token")
	t.Setenv("VAULT_CACERT", caFile)
	t.Setenv("VAULT_CLIENT_CERT", certFile)
	t.Setenv("VAULT_CLIENT_KEY", keyFile)
}

func TestReadGuestCredentialEnvThroughProxy_RequiresProxyEnv(t *testing.T) {
	t.Setenv("VAULT_ADDR", "")
	if _, err := readGuestCredentialEnvThroughProxy(context.Background()); err == nil {
		t.Fatal("readGuestCredentialEnvThroughProxy without VAULT_ADDR: want error, got nil")
	}
}

func TestReadGuestCredentialEnvThroughProxy_ReadsCredentialsFromVault(t *testing.T) {
	wantPath := "/v1/secret/data/" + config.ProjectCode + "/packer/guest-image"
	srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != wantPath {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"data": map[string]any{
				"data": map[string]any{
					"ssh_username":        "tester",
					"ssh_password":        "secret",
					"ssh_password_hash":   "hash",
					"ssh_public_key_path": "/tmp/id.pub",
				},
				"metadata": map[string]any{},
			},
		})
	}))
	defer srv.Close()

	setTestVaultProxyEnv(t, srv)
	a, _ := newOperationsApp(t, "")
	a.readGuestCredentialEnv = nil

	got, err := buildPackerExecutionEnv(context.Background(), a)
	if err != nil {
		t.Fatalf("buildPackerExecutionEnv: %v", err)
	}
	assertSingleEnvEntry(t, got, "PKR_VAR_ssh_username", "PKR_VAR_ssh_username=tester")
	assertSingleEnvEntry(t, got, "PKR_VAR_ssh_password", "PKR_VAR_ssh_password=secret")
	assertSingleEnvEntry(t, got, "PKR_VAR_ssh_password_hash", "PKR_VAR_ssh_password_hash=hash")
	assertSingleEnvEntry(t, got, "PKR_VAR_ssh_public_key_path", "PKR_VAR_ssh_public_key_path=/tmp/id.pub")
}

func TestPurgeBastionResiduals_DeletesMatchingMountsAndRoles(t *testing.T) {
	spec := vaultops.DefaultBastionPurgeSpec()
	mountName := spec.Prefix + "jwt-test"
	srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/v1/sys/auth":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": map[string]any{
					mountName + "/": map[string]any{"type": "jwt"},
					"approle/":      map[string]any{"type": "approle"},
				},
			})
		case r.Method == http.MethodDelete && r.URL.Path == "/v1/sys/auth/"+mountName:
			w.WriteHeader(http.StatusNoContent)
		case r.Method == http.MethodDelete && len(spec.KnownAppRoles) > 0 &&
			r.URL.Path == "/v1/auth/"+spec.AppRoleMount+"/role/"+spec.KnownAppRoles[0]:
			w.WriteHeader(http.StatusNoContent)
		case r.Method == http.MethodDelete:
			w.WriteHeader(http.StatusNotFound)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	setTestVaultProxyEnv(t, srv)
	client, err := clusterops.NewBastionClient(os.Getenv)
	if err != nil {
		t.Fatalf("NewBastionClient: %v", err)
	}
	a, out := newOperationsApp(t, "")
	if err := a.purgeBastionResiduals(context.Background(), client, spec); err != nil {
		t.Fatalf("purgeBastionResiduals: %v", err)
	}
	wantLine := "Deleted Bastion Vault object: sys/auth/" + mountName
	if !strings.Contains(out.String(), wantLine) {
		t.Errorf("output = %q, want it to contain %q", out.String(), wantLine)
	}
}

func TestPurgeBastionResiduals_PropagatesVaultError(t *testing.T) {
	srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()

	setTestVaultProxyEnv(t, srv)
	client, err := clusterops.NewBastionClient(os.Getenv)
	if err != nil {
		t.Fatalf("NewBastionClient: %v", err)
	}
	a, _ := newOperationsApp(t, "")
	if err := a.purgeBastionResiduals(context.Background(), client, vaultops.DefaultBastionPurgeSpec()); err == nil {
		t.Fatal("purgeBastionResiduals on 500 error: want error, got nil")
	}
}

func TestBuildPackerImage_PropagatesEnvError(t *testing.T) {
	t.Setenv("VAULT_ADDR", "")
	a, _ := newOperationsApp(t, "")
	err := a.buildPackerImage(context.Background(), "all")
	if !errors.Is(err, errVaultProxyEnvironmentMissing) {
		t.Fatalf("buildPackerImage error = %v, want errVaultProxyEnvironmentMissing", err)
	}
}

func TestBuildPackerImage_DispatchesSpecFiles(t *testing.T) {
	cases := []struct {
		name    string
		arg     string
		wantErr error
	}{
		{"explicit yaml path", "missing.yaml", os.ErrNotExist},
		{"named spec under packer/specs", "example-service", packerops.ErrInvalidImageSpec},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
			a, _ := newOperationsApp(t, "")
			specDir := filepath.Join(a.packerDir, "specs")
			if err := os.MkdirAll(specDir, 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(filepath.Join(specDir, "example-service.yaml"), []byte("name: example-service\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			if err := a.buildPackerImage(context.Background(), c.arg); !errors.Is(err, c.wantErr) {
				t.Fatalf("buildPackerImage(%s) error = %v, want %v", c.arg, err, c.wantErr)
			}
		})
	}
}

func TestBuildPackerImage_UsesEmbeddedSpecWithoutPackerDir(t *testing.T) {
	t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
	binDir := t.TempDir()
	marker := filepath.Join(binDir, "packer-invoked")
	fakePacker := filepath.Join(binDir, "packer")
	script := "#!/bin/sh\necho \"$@\" >> \"" + marker + "\"\nexit 1\n"
	if err := os.WriteFile(fakePacker, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	a, _ := newOperationsApp(t, "")
	a.packerDir = filepath.Join(t.TempDir(), "nonexistent-packer")

	err := a.buildPackerImage(context.Background(), "services/ubuntu-26.04/vault-2.2.0")
	if err == nil {
		t.Fatal("buildPackerImage error = nil, want packer execution failure from fake binary")
	}
	if strings.Contains(err.Error(), "unknown Packer base") {
		t.Fatalf("buildPackerImage failed with %q, want embedded spec resolution without packerDir", err)
	}
	if _, statErr := os.Stat(marker); statErr != nil {
		t.Fatalf("fake packer was not invoked (err=%v, build err=%v)", statErr, err)
	}
}

func installRecordingPacker(t *testing.T) string {
	t.Helper()
	binDir := t.TempDir()
	orderFile := filepath.Join(binDir, "build-order")
	script := "#!/bin/sh\nset -eu\n" +
		"if [ \"$1\" = \"build\" ]; then\n" +
		"  var_file=\"${2#-var-file=}\"\n" +
		"  sed -n 's/.*\"build_name\": \"\\([^\"]*\\)\".*/\\1/p' \"$var_file\" >> \"" + orderFile + "\"\n" +
		"fi\n"
	if err := os.WriteFile(filepath.Join(binDir, "packer"), []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))
	return orderFile
}

func TestBuildPackerImage_AllBuildsDistroBeforeServices(t *testing.T) {
	t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
	orderFile := installRecordingPacker(t)

	a, _ := newOperationsApp(t, "")
	a.env.Set(config.KeyAllPackerBases, "services/ubuntu-24.04/etcd-3.5.14 distro/ubuntu-24.04")

	if err := a.buildPackerImage(context.Background(), "all"); err != nil {
		t.Fatalf("buildPackerImage(all): %v", err)
	}

	raw, err := os.ReadFile(orderFile)
	if err != nil {
		t.Fatalf("read build order: %v", err)
	}
	got := strings.Fields(string(raw))
	want := "ubuntu-24.04 ubuntu-24.04-etcd-3.5.14"
	if strings.Join(got, " ") != want {
		t.Fatalf("build order = %q, want %q (distro MUST build before services)", strings.Join(got, " "), want)
	}
}

func TestBuildPackerImage_ExplicitYAMLSpecCleansOutputBeforeBuild(t *testing.T) {
	t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
	installRecordingPacker(t)

	a, _ := newOperationsApp(t, "")
	staleFile := filepath.Join(a.packerDir, "output", "example-yaml-service", "stale.qcow2")
	if err := os.MkdirAll(filepath.Dir(staleFile), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(staleFile, []byte("stale"), 0o600); err != nil {
		t.Fatal(err)
	}

	specPath := filepath.Join(t.TempDir(), "custom.yaml")
	specYAML := "name: example-yaml-service\nstage: services\nvnc_port: 5993\nsource_image: packer/output/ubuntu-24-updated/ubuntu-24-updated.qcow2\nplaybook: ansible/playbooks/provision_base_image.yaml\ncommon_spec:\n  cpus: 2\n  memory: 4096\n  disk_size: 20480\nos_spec:\n  distro: ubuntu\n  version: \"24\"\n"
	if err := os.WriteFile(specPath, []byte(specYAML), 0o600); err != nil {
		t.Fatal(err)
	}

	if err := a.buildPackerImage(context.Background(), specPath); err != nil {
		t.Fatalf("buildPackerImage(%s): %v", specPath, err)
	}
	if _, err := os.Stat(staleFile); !os.IsNotExist(err) {
		t.Errorf("stale artifact %s still exists after explicit YAML build; want Clean before build", staleFile)
	}
}

func TestBuildPackerImage_InvalidYAMLSpecPreservesExistingOutput(t *testing.T) {
	t.Setenv("VAULT_ADDR", "https://127.0.0.1:18211")
	a, _ := newOperationsApp(t, "")
	specDir := filepath.Join(a.packerDir, "specs")
	staleFile := filepath.Join(a.packerDir, "output", "example-service", "stale.qcow2")
	for _, dir := range []string{specDir, filepath.Dir(staleFile)} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(specDir, "example-service.yaml"), []byte("name: example-service\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(staleFile, []byte("stale"), 0o600); err != nil {
		t.Fatal(err)
	}

	err := a.buildPackerImage(context.Background(), "example-service")
	if !errors.Is(err, packerops.ErrInvalidImageSpec) {
		t.Fatalf("buildPackerImage(invalid named spec) = %v, want ErrInvalidImageSpec", err)
	}
	if _, statErr := os.Stat(staleFile); statErr != nil {
		t.Errorf("stale artifact %s was deleted before validating spec: %v", staleFile, statErr)
	}
}

func TestReadNetworkCIDRThroughProxy_RequiresProxyEnv(t *testing.T) {
	t.Setenv("VAULT_ADDR", "")
	_, err := readNetworkCIDRThroughProxy(context.Background())
	if !errors.Is(err, errVaultProxyEnvironmentMissing) {
		t.Fatalf("readNetworkCIDRThroughProxy without VAULT_ADDR = %v, want errVaultProxyEnvironmentMissing", err)
	}
}

func TestReadNetworkCIDRThroughProxy_ReadsRegistryNetworkCIDR(t *testing.T) {
	srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/v1/registry/data/platform/network/allocation" {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"data": map[string]any{
				"data": map[string]any{
					"network_cidr": "10.64.0.0/16",
				},
				"metadata": map[string]any{},
			},
		})
	}))
	defer srv.Close()

	setTestVaultProxyEnv(t, srv)
	got, err := readNetworkCIDRThroughProxy(context.Background())
	if err != nil {
		t.Fatalf("readNetworkCIDRThroughProxy: %v", err)
	}
	if got != "10.64.0.0/16" {
		t.Errorf("readNetworkCIDRThroughProxy = %q, want 10.64.0.0/16", got)
	}
}

func TestReadNetworkCIDRThroughProxy_RejectsMissingOrInvalidCIDR(t *testing.T) {
	cases := []struct {
		name string
		data map[string]any
	}{
		{"missing field", map[string]any{}},
		{"invalid cidr", map[string]any{"network_cidr": "not-a-cidr"}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.Header().Set("Content-Type", "application/json")
				_ = json.NewEncoder(w).Encode(map[string]any{
					"data": map[string]any{
						"data":     c.data,
						"metadata": map[string]any{},
					},
				})
			}))
			defer srv.Close()

			setTestVaultProxyEnv(t, srv)
			if _, err := readNetworkCIDRThroughProxy(context.Background()); err == nil {
				t.Fatalf("readNetworkCIDRThroughProxy(%s) = nil, want error", c.name)
			}
		})
	}
}

func TestRunHypervisorPlaybook_PassesMSSClampCIDRExtraVar(t *testing.T) {
	binDir := t.TempDir()
	argsFile := filepath.Join(binDir, "ansible-args")
	fakePlaybook := filepath.Join(binDir, "ansible-playbook")
	script := "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"" + argsFile + "\"\n"
	if err := os.WriteFile(fakePlaybook, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", binDir+string(os.PathListSeparator)+os.Getenv("PATH"))

	a, _ := newOperationsApp(t, "")
	if err := os.MkdirAll(a.ansibleDir, 0o755); err != nil {
		t.Fatal(err)
	}
	a.readHypervisorMSSClampCIDR = func(context.Context) (string, error) {
		return "10.64.0.0/16", nil
	}

	if err := a.runHypervisorPlaybook(context.Background()); err != nil {
		t.Fatalf("runHypervisorPlaybook: %v", err)
	}

	raw, err := os.ReadFile(argsFile)
	if err != nil {
		t.Fatalf("read recorded args: %v", err)
	}
	args := string(raw)
	if !strings.Contains(args, "hypervisor_baseline_mss_clamp_cidr") || !strings.Contains(args, "10.64.0.0/16") {
		t.Errorf("ansible-playbook args = %q, want hypervisor_baseline_mss_clamp_cidr and 10.64.0.0/16", args)
	}
}
