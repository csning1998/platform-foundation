package vaultops

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"net/http"
	"slices"
	"strings"

	vaultapi "github.com/hashicorp/vault/api"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
)

// ErrInvalidPurgePrefix guards against an empty prefix matching unrelated Vault mounts and roles.
var ErrInvalidPurgePrefix = errors.New("vaultops: purge prefix must not be empty")

type PurgeSpec struct {
	Prefix        string
	AppRoleMount  string
	PKIMount      string
	KnownAppRoles []string
	KnownPKIRoles []string
}

func NewBastionPurgeSpec(ownerCode, appRoleMount, pkiMount string) PurgeSpec {
	prefix := ownerCode + "-"
	return PurgeSpec{
		Prefix:       prefix,
		AppRoleMount: appRoleMount,
		PKIMount:     pkiMount,
		KnownAppRoles: []string{
			prefix + "spire-parent-upstream-authority",
		},
		KnownPKIRoles: []string{
			prefix + "haproxy-frontend",
			prefix + "spire-parent",
			prefix + "vault-downstream-frontend",
			prefix + "harbor-origin-frontend",
			prefix + "harbor-upstream-frontend",
		},
	}
}

func DefaultBastionPurgeSpec() PurgeSpec {
	return NewBastionPurgeSpec(config.ProjectCode, "approle", "pki-leaf-platform")
}

// PurgeBastionResiduals excludes KV secret/ mounts to preserve operator-managed credentials during infrastructure teardown.
func PurgeBastionResiduals(ctx context.Context, client *vaultapi.Client, spec PurgeSpec) ([]string, error) {
	if spec.Prefix == "" {
		return nil, ErrInvalidPurgePrefix
	}

	deleted, err := disablePrefixedAuthMounts(ctx, client, spec.Prefix)
	if err != nil {
		return deleted, err
	}

	for _, group := range []struct {
		pathPrefix string
		roles      []string
	}{
		{"auth/" + spec.AppRoleMount + "/role/", spec.KnownAppRoles},
		{spec.PKIMount + "/roles/", spec.KnownPKIRoles},
	} {
		removed, err := deletePrefixedRoles(ctx, client, spec.Prefix, group.pathPrefix, group.roles)
		deleted = append(deleted, removed...)
		if err != nil {
			return deleted, err
		}
	}

	return deleted, nil
}

func disablePrefixedAuthMounts(ctx context.Context, client *vaultapi.Client, prefix string) ([]string, error) {
	auths, err := client.Sys().ListAuthWithContext(ctx)
	if err != nil {
		return nil, fmt.Errorf("vaultops: list sys/auth: %w", err)
	}
	var deleted []string
	for _, mount := range slices.Sorted(maps.Keys(auths)) {
		name := strings.TrimSuffix(mount, "/")
		if !strings.HasPrefix(name, prefix) {
			continue
		}
		if err := client.Sys().DisableAuthWithContext(ctx, name); err != nil {
			return deleted, fmt.Errorf("vaultops: disable auth %s: %w", name, err)
		}
		deleted = append(deleted, "sys/auth/"+name)
	}
	return deleted, nil
}

func deletePrefixedRoles(ctx context.Context, client *vaultapi.Client, prefix, pathPrefix string, roles []string) ([]string, error) {
	var deleted []string
	for _, role := range roles {
		if !strings.HasPrefix(role, prefix) {
			continue
		}
		path := pathPrefix + role
		ok, err := deleteOptionalRole(ctx, client, path)
		if err != nil {
			return deleted, err
		}
		if ok {
			deleted = append(deleted, path)
		}
	}
	return deleted, nil
}

func deleteOptionalRole(ctx context.Context, client *vaultapi.Client, path string) (bool, error) {
	if _, err := client.Logical().DeleteWithContext(ctx, path); err != nil {
		var respErr *vaultapi.ResponseError
		if errors.As(err, &respErr) && respErr.StatusCode == http.StatusNotFound {
			return false, nil
		}
		return false, fmt.Errorf("vaultops: delete %s: %w", path, err)
	}
	return true, nil
}
