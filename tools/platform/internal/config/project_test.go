package config

import "testing"

func TestDownstreamVaultLayers_ExposeCanonicalNames(t *testing.T) {
	cases := []struct {
		name string
		got  string
		want string
	}{
		{"DownstreamVaultLayer", DownstreamVaultLayer, "platform-vault-downstream-frontend"},
		{"DownstreamVaultTenantsLayer", DownstreamVaultTenantsLayer, "security-vault-downstream-tenants"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if c.got != c.want {
				t.Errorf("%s = %q, want %q", c.name, c.got, c.want)
			}
		})
	}
}
