package packerfactory

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	vaultapi "github.com/hashicorp/vault/api"
)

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
