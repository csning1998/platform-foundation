package vaultops

import (
	"context"

	vaultapi "github.com/hashicorp/vault/api"

	"gitlab.com/csning1998-lab/parent-group-governance/tools/governance/pkg/vaultclient"
)

type Paths struct {
	ProjectRoot        string
	AnsibleDir         string
	TerraformDir       string
	Home               string
	bastionVaultAddr   string
	bastionVaultCACert string
}

func NewPaths(projectRoot, ansibleDir, terraformDir, home, bastionVaultAddr, bastionVaultCACert string) Paths {
	return Paths{
		ProjectRoot:        projectRoot,
		AnsibleDir:         ansibleDir,
		TerraformDir:       terraformDir,
		Home:               home,
		bastionVaultAddr:   bastionVaultAddr,
		bastionVaultCACert: bastionVaultCACert,
	}
}

type SealStatus = vaultclient.SealStatus

// InspectStatusAt returns a zero SealStatus when addr is empty or unreachable instead of surfacing a transport error.
func InspectStatusAt(ctx context.Context, addr, caCert string) SealStatus {
	if addr == "" {
		return SealStatus{}
	}
	return vaultclient.InspectStatus(ctx, vaultclient.Config{
		Address:    addr,
		CACertPath: caCert,
	})
}

func InspectBastionStatus(ctx context.Context, p Paths) SealStatus {
	return InspectStatusAt(ctx, p.bastionVaultAddr, p.bastionVaultCACert)
}

func GetBastionStatus(ctx context.Context, p Paths) (running, sealed bool, err error) {
	if p.bastionVaultAddr == "" {
		return false, false, nil
	}
	client, err := vaultclient.NewClient(vaultclient.Config{
		Address:    p.bastionVaultAddr,
		CACertPath: p.bastionVaultCACert,
	})
	if err != nil {
		return false, false, err
	}
	return vaultclient.ProbeState(ctx, client)
}

func ReadKVv2Field(ctx context.Context, client *vaultapi.Client, mountPath, secretPath, field string) (value string, ok bool) {
	return vaultclient.ReadKVv2Field(ctx, client, mountPath, secretPath, field)
}
