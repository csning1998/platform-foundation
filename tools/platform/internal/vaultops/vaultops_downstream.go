package vaultops

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"github.com/apenella/go-ansible/v2/pkg/playbook"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ansibleops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/terraformops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
)

var (
	ErrProxyEnvironmentMissing    = errors.New("vaultops: VAULT_ADDR, VAULT_CACERT, VAULT_TOKEN, VAULT_CLIENT_CERT, or VAULT_CLIENT_KEY is empty, allow the .envrc with direnv allow or run eval \"$(vault-proxy-env " + config.VaultProxyIdentity + ")\"")
	ErrDownstreamInventoryMissing = errors.New("vaultops: the Downstream Vault has no VM runtime inventory, apply " + config.DownstreamVaultLayer + " first, and the Talos runtime unseals through transit without this command")
)

// proxyEnvironmentKeys matches the ambient Vault Proxy variables required by Ansible utils_vault_operator_login and group_vars.
var proxyEnvironmentKeys = []string{"VAULT_ADDR", "VAULT_CACERT", "VAULT_TOKEN", "VAULT_CLIENT_CERT", "VAULT_CLIENT_KEY"}

type DownstreamInventory struct {
	Inventory  string
	UnsealVars string
}

type genericClusterOutput struct {
	Enabled        bool   `json:"enabled"`
	InventoryPath  string `json:"ansible_inventory_path"`
	UnsealVarsPath string `json:"ansible_unseal_vars_path"`
}

func (p Paths) resolveDownstreamLayerDir() string {
	return filepath.Join(p.TerraformDir, "layers", config.DownstreamVaultLayer)
}

func ReadDownstreamInventory(ctx context.Context, layerDir string) (DownstreamInventory, error) {
	backendEnv, err := terraformops.BuildLayerBackendEnv(os.Getenv(terraformops.StateBaseEnvKey), layerDir)
	if err != nil {
		return DownstreamInventory{}, err
	}
	var stdout, stderr bytes.Buffer
	cmd := exec.CommandContext(ctx, "terraform", "-chdir="+layerDir, "output", "-json", "generic_cluster")
	cmd.Env = append(os.Environ(), backendEnv...)
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	if err := cmd.Run(); err != nil {
		return DownstreamInventory{}, fmt.Errorf("%w: terraform output of %s: %w: %s",
			ErrDownstreamInventoryMissing, filepath.Base(layerDir), err, strings.TrimSpace(stderr.String()))
	}
	return DecodeDownstreamInventory(stdout.Bytes())
}

func DecodeDownstreamInventory(data []byte) (DownstreamInventory, error) {
	var out genericClusterOutput
	if err := json.Unmarshal(data, &out); err != nil {
		return DownstreamInventory{}, fmt.Errorf("vaultops: decode the generic_cluster output: %w", err)
	}
	if !out.Enabled || out.InventoryPath == "" || out.UnsealVarsPath == "" {
		return DownstreamInventory{}, ErrDownstreamInventoryMissing
	}
	inv := DownstreamInventory{Inventory: out.InventoryPath, UnsealVars: out.UnsealVarsPath}
	for _, file := range []string{inv.Inventory, inv.UnsealVars} {
		if _, err := os.Stat(file); err != nil {
			return DownstreamInventory{}, fmt.Errorf("%w: %w", ErrDownstreamInventoryMissing, err)
		}
	}
	return inv, nil
}

func UnsealDownstream(ctx context.Context, p Paths, getenv func(string) string, out *ui.Printer) error {
	for _, key := range proxyEnvironmentKeys {
		if getenv(key) == "" {
			return ErrProxyEnvironmentMissing
		}
	}
	inv, err := ReadDownstreamInventory(ctx, p.resolveDownstreamLayerDir())
	if err != nil {
		return err
	}

	opts := &playbook.AnsiblePlaybookOptions{
		Inventory:     inv.Inventory,
		Tags:          "vault-unseal",
		ExtraVarsFile: []string{"@" + inv.UnsealVars},
	}
	playbookFile := filepath.Join(p.AnsibleDir, "playbooks", "playbook_platform.yaml")
	if err := ansibleops.RunPlaybook(ctx, p.AnsibleDir, p.AnsibleDir, playbookFile, opts); err != nil {
		return fmt.Errorf("vaultops: Downstream Vault unseal playbook: %w", err)
	}
	out.Print(ui.OK, "[Downstream Vault] Unseal playbook execution completed.")
	return nil
}
