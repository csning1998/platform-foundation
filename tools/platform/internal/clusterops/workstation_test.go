package clusterops

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/operatorops"
)

const keycloakWrapper = "spire-fetch-example-owner"

type workstationFixture struct {
	ws      Workstation
	vault   *vaultFixture
	runtime string
	env     map[string]string
}

func operatorEntry(service, component, vault string) map[string]any {
	return map[string]any{
		"auth_mount": "spire-parent-jwt-svid-provider",
		"role_name":  "example-owner-terraform-operator-" + service + "-" + component,
		"cluster_config": map[string]any{
			"vault": vault, "kv_mount": "secret", "kv_path": "example-owner/" + service + "/" + component + "/cluster-config",
		},
	}
}

func writeTenantsOutput(t *testing.T, address, caFile string) string {
	t.Helper()
	outputs := map[string]any{
		"vault_downstream_url":          map[string]any{"value": address},
		"vault_downstream_ca_cert_path": map[string]any{"value": caFile},
		"vault_downstream_operators": map[string]any{"value": map[string]any{
			"keycloak":         map[string]any{"frontend": operatorEntry("keycloak", "frontend", "downstream")},
			"vault-downstream": map[string]any{"frontend": operatorEntry("vault-downstream", "frontend", "bastion")},
			"harbor-upstream":  map[string]any{"frontend": operatorEntry("harbor-upstream", "frontend", "bastion")},
		}},
	}
	content, err := json.Marshal(outputs)
	if err != nil {
		t.Fatalf("marshal tenants output: %v", err)
	}
	path := filepath.Join(t.TempDir(), "output.json")
	err = os.WriteFile(path, content, 0o600)
	if err != nil {
		t.Fatalf("write tenants output: %v", err)
	}
	return path
}

func newWorkstationFixture(t *testing.T, kubectlBody string) *workstationFixture {
	t.Helper()
	f := &workstationFixture{
		vault: newVaultFixture(t, map[string]map[string]any{
			"example-owner/keycloak/frontend/cluster-config":         clusterConfigSecret(),
			"example-owner/vault-downstream/frontend/cluster-config": clusterConfigSecret(),
		}),
		runtime: t.TempDir(),
	}
	bin, wrappers := t.TempDir(), t.TempDir()
	writeExecutable(t, bin, "terraform", `cat "`+writeTenantsOutput(t, f.vault.server.URL, f.vault.caFile)+`"`)
	writeExecutable(t, bin, "kubectl", kubectlBody)
	writeExecutable(t, wrappers, keycloakWrapper, `[ "$1" = "-spiffeID" ] && [ "$2" = "/example-owner/terraform-operator/keycloak/frontend" ] || exit 1; printf '{"jwt":"eyJ.keycloak.sig"}'`)
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("GITLAB_TERRAFORM_STATE_BASE", testStateBase)

	certFile, keyFile := writeClientCertificate(t, "operator-example-owner")
	f.env = map[string]string{
		"XDG_RUNTIME_DIR":   f.runtime,
		"VAULT_ADDR":        f.vault.server.URL,
		"VAULT_TOKEN":       "s.tenant",
		"VAULT_CACERT":      f.vault.caFile,
		"VAULT_CLIENT_CERT": certFile,
		"VAULT_CLIENT_KEY":  keyFile,
	}
	f.ws = Workstation{
		TenantsLayerDir: "/example-repo/terraform/layers/security-vault-downstream-tenants",
		Operator:        operatorops.Config{WrapperDir: wrappers, OwnerCode: "example-owner"},
		Getenv:          func(key string) string { return f.env[key] },
	}
	return f
}

const reportNodes = `printf '172.16.130.200 '`

func (f *workstationFixture) assertRuntimeEmpty(t *testing.T) {
	t.Helper()
	entries, err := os.ReadDir(f.runtime)
	if err != nil || len(entries) != 0 {
		t.Errorf("runtime directory contains %v, %v, want no session directory", entries, err)
	}
}

func TestOpenSession_AuthenticatesOnDownstreamVault(t *testing.T) {
	f := newWorkstationFixture(t, reportNodes)

	session, err := f.ws.OpenSession(context.Background(), "keycloak/frontend")
	if err != nil {
		t.Fatalf("OpenSession: %v", err)
	}
	if filepath.Dir(session.Dir) != f.runtime || session.NodesErr != nil || !slices.Equal(session.Nodes, []string{"172.16.130.200"}) {
		t.Errorf("session = %+v, want a directory below %s with node 172.16.130.200", session, f.runtime)
	}
	assertFileContains(t, session.KubeconfigPath(), "kind: Config")
	assertFileContains(t, filepath.Join(session.Dir, "talosconfig"), "endpoints: [172.16.130.200]")

	// Verifies the Downstream Vault login request omits the X-Vault-Token header, preventing Bastion tenant tokens from leaking across Vault boundaries.
	for _, want := range []string{
		"PUT /v1/auth/spire-parent-jwt-svid-provider/login token=",
		"GET /v1/secret/data/example-owner/keycloak/frontend/cluster-config token=s.downstream",
	} {
		if !slices.Contains(f.vault.recorded(), want) {
			t.Errorf("requests = %q, want %q", f.vault.recorded(), want)
		}
	}
}

func TestOpenSession_AuthenticatesOnBastionVault(t *testing.T) {
	f := newWorkstationFixture(t, reportNodes)

	_, err := f.ws.OpenSession(context.Background(), "vault-downstream/frontend")
	if err != nil {
		t.Fatalf("OpenSession: %v", err)
	}
	want := []string{"GET /v1/secret/data/example-owner/vault-downstream/frontend/cluster-config token=s.tenant"}
	if !slices.Equal(f.vault.recorded(), want) {
		t.Errorf("requests = %q, want %q alone", f.vault.recorded(), want)
	}
}

func TestOpenSession_RendersTalosconfigWithoutEndpointsWhenAPIServerUnreachable(t *testing.T) {
	f := newWorkstationFixture(t, `echo "Unable to connect to the server" >&2; exit 1`)

	session, err := f.ws.OpenSession(context.Background(), "keycloak/frontend")
	if err != nil {
		t.Fatalf("OpenSession: %v", err)
	}
	if session.NodesErr == nil || len(session.Nodes) != 0 {
		t.Errorf("session = %+v, want NodesErr and no nodes", session)
	}
	content, err := os.ReadFile(filepath.Join(session.Dir, "talosconfig"))
	if err != nil || strings.Contains(string(content), "endpoints:") {
		t.Errorf("talosconfig = %q, %v, want no endpoints", content, err)
	}
}

func TestOpenSession_FailsWithoutSessionFiles(t *testing.T) {
	cases := []struct {
		name    string
		arg     string
		prepare func(f *workstationFixture)
		want    error
	}{
		{"invalid argument", "keycloak", nil, ErrInvalidTarget},
		{"unknown target", "gitlab/praefect", nil, ErrUnknownTarget},
		{"absent leaf", "harbor-upstream/frontend", nil, ErrClusterConfigMissing},
		{"absent wrapper", "keycloak/frontend", func(f *workstationFixture) { f.ws.Operator.WrapperDir = f.runtime }, operatorops.ErrWrapperMissing},
		{"no vault proxy environment", "vault-downstream/frontend", func(f *workstationFixture) { delete(f.env, "VAULT_TOKEN") }, ErrProxyEnvironmentMissing},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			f := newWorkstationFixture(t, reportNodes)
			if c.prepare != nil {
				c.prepare(f)
			}
			_, err := f.ws.OpenSession(context.Background(), c.arg)
			if !errors.Is(err, c.want) {
				t.Errorf("OpenSession(%q) error = %v, want %v", c.arg, err, c.want)
			}
			f.assertRuntimeEmpty(t)
		})
	}
}

func TestCreateSession_RemovesDirectoryOnWriteFailure(t *testing.T) {
	// Pre-creating talosconfig inside the kubectl stub forces an O_EXCL write failure after kubeconfig succeeds, exercising partial-write cleanup.
	f := newWorkstationFixture(t, `touch "$(dirname "$2")/talosconfig"; printf '10.0.0.1 '`)

	_, err := f.ws.CreateSession(context.Background(), operatorops.OperatorSubject{Service: "keycloak", Component: "frontend"},
		Credential{Kubeconfig: []byte("kind: Config\n")})
	if err == nil {
		t.Fatal("CreateSession error = nil, want the talosconfig write failure")
	}
	f.assertRuntimeEmpty(t)
}

func TestCreateSession_FailsWithoutRuntimeDir(t *testing.T) {
	f := newWorkstationFixture(t, reportNodes)
	f.env["XDG_RUNTIME_DIR"] = filepath.Join(f.runtime, "absent")

	_, err := f.ws.CreateSession(context.Background(), operatorops.OperatorSubject{Service: "keycloak", Component: "frontend"}, Credential{})
	if err == nil {
		t.Error("CreateSession error = nil, want a failure below an absent runtime directory")
	}
}

func assertFileContains(t *testing.T, path, want string) {
	t.Helper()
	content, err := os.ReadFile(path)
	if err != nil || !strings.Contains(string(content), want) {
		t.Errorf("%s = %q, %v, want %q", filepath.Base(path), content, err, want)
	}
}
