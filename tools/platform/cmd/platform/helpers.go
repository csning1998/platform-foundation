package main

import (
	"os"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/vaultops"
)

func (a *app) newVaultPaths() vaultops.Paths {
	return vaultops.NewPaths(
		a.root, a.ansibleDir, a.terraform, a.home,
		a.resolveBastionVaultAddr(),
		os.Getenv("VAULT_CACERT"),
	)
}

func (a *app) resolveBastionVaultAddr() string {
	if a.bastionVaultAddr != "" {
		return a.bastionVaultAddr
	}
	return os.Getenv("VAULT_ADDR")
}

func getConfiguredPackerBases(env *config.Env) []string {
	return splitWhitespaceFields(env.Get(config.KeyAllPackerBases))
}

func getConfiguredTerraformLayers(env *config.Env) []string {
	return splitWhitespaceFields(env.Get(config.KeyAllTerraformLayers))
}

func splitWhitespaceFields(s string) []string {
	var out []string
	field := ""
	for _, r := range s {
		if r == ' ' || r == '\t' {
			if field != "" {
				out = append(out, field)
				field = ""
			}
			continue
		}
		field += string(r)
	}
	if field != "" {
		out = append(out, field)
	}
	return out
}
