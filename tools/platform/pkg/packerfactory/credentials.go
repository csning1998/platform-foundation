package packerfactory

import (
	"context"
	"errors"
	"fmt"

	vaultapi "github.com/hashicorp/vault/api"
)

var (
	// ErrGuestCredentialMissing reports a Vault guest-image secret missing one of the required SSH fields.
	ErrGuestCredentialMissing = errors.New("packerfactory: the guest VM credentials lack a field")

	guestCredentialFields = []string{"ssh_username", "ssh_password", "ssh_password_hash", "ssh_public_key_path"}
)

// ReadGuestCredentialEnv reads guest VM SSH credentials from Vault KV v2 at kvPath and returns PKR_VAR_* entries.
func ReadGuestCredentialEnv(ctx context.Context, client *vaultapi.Client, kvPath string) ([]string, error) {
	secret, err := client.KVv2("secret").Get(ctx, kvPath)
	if err != nil {
		return nil, fmt.Errorf("packerfactory: read secret/%s: %w", kvPath, err)
	}
	env := make([]string, 0, len(guestCredentialFields))
	for _, field := range guestCredentialFields {
		value, ok := secret.Data[field].(string)
		if !ok || value == "" {
			return nil, fmt.Errorf("%w: %s", ErrGuestCredentialMissing, field)
		}
		env = append(env, "PKR_VAR_"+field+"="+value)
	}
	return env, nil
}
