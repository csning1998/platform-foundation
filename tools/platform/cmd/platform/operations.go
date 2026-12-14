package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/apenella/go-ansible/v2/pkg/playbook"
	vaultapi "github.com/hashicorp/vault/api"
	"gitlab.com/csning1998-lab/terraform/terraform-provider-sshclient/sshops"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ansibleops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/clusterops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/libvirtops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/packerops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/sshclientops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/terraformops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/vaultops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

// sshLogger adapts *ui.Printer to sshops.Logger because external modules cannot import internal UI packages.
type sshLogger struct{ p *ui.Printer }

func (l sshLogger) Print(level sshops.Level, msg string) {
	switch level {
	case sshops.Step:
		l.p.Print(ui.Step, msg)
	case sshops.Task:
		l.p.Print(ui.Task, msg)
	case sshops.Warn:
		l.p.Print(ui.Warn, msg)
	case sshops.Error:
		l.p.Print(ui.Error, msg)
	case sshops.OK:
		l.p.Print(ui.OK, msg)
	default:
		l.p.Print(ui.Info, msg)
	}
}

func (l sshLogger) PrintDivider(char string) { l.p.PrintDivider(char) }

func (a *app) reportVaultStatus(ctx context.Context) error {
	a.printVaultStatusBanner(ctx)
	bastion := vaultops.InspectBastionStatus(ctx, a.newVaultPaths())
	if !bastion.Reachable {
		return fmt.Errorf("bastion vault is unreachable at %s", a.resolveBastionVaultAddr())
	}
	return nil
}

func (a *app) unsealDownstreamVault(ctx context.Context) error {
	return vaultops.UnsealDownstream(ctx, a.newVaultPaths(), os.Getenv, a.out)
}

func (a *app) generateSSHKey(keyName string, overwrite bool) error {
	path, err := sshops.GenerateKey(a.home, keyName, "ed25519", overwrite, sshLogger{a.out})
	if err != nil {
		return err
	}
	a.env.Set(config.KeySSHPrivateKey, path)
	if err := a.env.Save(); err != nil {
		return err
	}
	a.out.Print(ui.Info, "In Terraform: ssh_private_key_path = \""+path+"\"")
	a.out.Print(ui.Info, "In Packer: ssh_public_key_path  = \""+path+".pub\"")
	return nil
}

func (a *app) verifySSHConnectivity() error {
	if !sshops.KeyExists(a.env.Get(config.KeySSHPrivateKey)) {
		return fmt.Errorf("SSH_PRIVATE_KEY not set or missing; execute 'platform ssh keygen' first")
	}
	return sshops.VerifyConnectivity(a.home, sshLogger{a.out})
}

func (a *app) verifyEnvironment() error {
	var missing []string
	group := ""
	for _, c := range config.VerifyNativeEnvironment() {
		if c.Group != group {
			a.out.Print(ui.Step, "Checking "+c.Group+"...")
			group = c.Group
		}
		if c.Installed {
			a.out.Print(ui.Info, c.Name+": Installed")
		} else {
			a.out.Print(ui.Warn, c.Name+": Missing")
			missing = append(missing, c.Name)
		}
	}
	a.out.PrintDivider("")
	if len(missing) > 0 {
		return fmt.Errorf("verification failed: missing required tools: %s", strings.Join(missing, ", "))
	}
	a.out.Print(ui.OK, "Verification successful: All required tools are installed.")
	return nil
}

const hypervisorInventoryYAML = "---\nall:\n  hosts:\n    localhost:\n      ansible_connection: local\n"

// A temporary inventory inside a.ansibleDir provides the base directory from which Ansible resolves group_vars.
func (a *app) runHypervisorPlaybook(ctx context.Context) error {
	readCIDR := a.readHypervisorMSSClampCIDR
	if readCIDR == nil {
		readCIDR = readNetworkCIDRThroughProxy
	}
	mssClampCIDR, err := readCIDR(ctx)
	if err != nil {
		return fmt.Errorf("ansible-playbook: resolve hypervisor_baseline_mss_clamp_cidr: %w", err)
	}

	inventory, err := os.CreateTemp(a.ansibleDir, "inventory-hypervisor-baseline-*.yaml")
	if err != nil {
		return fmt.Errorf("ansible-playbook: create temporary inventory: %w", err)
	}
	defer func() { _ = os.Remove(inventory.Name()) }()

	if _, err := inventory.WriteString(hypervisorInventoryYAML); err != nil {
		_ = inventory.Close()
		return fmt.Errorf("ansible-playbook: write temporary inventory: %w", err)
	}
	if err := inventory.Close(); err != nil {
		return fmt.Errorf("ansible-playbook: close temporary inventory: %w", err)
	}

	target := filepath.Join("ansible", "playbooks", "playbook_hypervisor.yaml")
	opts := &playbook.AnsiblePlaybookOptions{
		AskBecomePass: true,
		Inventory:     inventory.Name(),
		ExtraVars: map[string]any{
			"hypervisor_baseline_mss_clamp_cidr": mssClampCIDR,
		},
	}
	if err := ansibleops.RunPlaybook(ctx, a.ansibleDir, a.root, target, opts); err != nil {
		return fmt.Errorf("ansible-playbook: %w", err)
	}
	a.out.Print(ui.OK, "Hypervisor configuration applied.")
	return nil
}

func readNetworkCIDRThroughProxy(ctx context.Context) (string, error) {
	if os.Getenv("VAULT_ADDR") == "" {
		return "", errVaultProxyEnvironmentMissing
	}
	client, err := clusterops.NewBastionClient(os.Getenv)
	if err != nil {
		return "", err
	}
	cidr, ok := vaultops.ReadKVv2Field(ctx, client, "registry", "platform/network/allocation", "network_cidr")
	cidr = strings.TrimSpace(cidr)
	if !ok || cidr == "" {
		return "", errors.New("network_cidr is missing or empty in registry/platform/network/allocation")
	}
	if _, err := netip.ParsePrefix(cidr); err != nil {
		return "", fmt.Errorf("invalid network_cidr %q in registry/platform/network/allocation: %w", cidr, err)
	}
	return cidr, nil
}

func (a *app) purgeAllPackerArtifacts() error {
	return packerops.Clean(a.packerDir, "all", getConfiguredPackerBases(a.env), a.packerCache, a.out)
}

func (a *app) buildPackerImage(ctx context.Context, base string) error {
	env, err := buildPackerExecutionEnv(ctx, a)
	if err != nil {
		return err
	}
	if base == "all" {
		return a.buildAllPackerImages(ctx, env)
	}
	if strings.HasSuffix(base, ".yaml") || strings.HasSuffix(base, ".yml") {
		return a.buildPackerSpecFile(ctx, base, env)
	}
	return a.buildNamedPackerTarget(ctx, base, env)
}

func (a *app) buildPackerSpecFile(ctx context.Context, specPath string, env []string) error {
	spec, err := packerfactory.LoadImageSpec(specPath)
	if err != nil {
		return err
	}
	if err := packerops.Clean(a.packerDir, spec.Name, nil, a.packerCache, a.out); err != nil {
		return err
	}
	return packerops.BuildSpec(ctx, a.root, spec, env, a.out)
}

func orderPackerBasesByStage(bases []string) []string {
	var distro, rest []string
	for _, b := range bases {
		spec, err := packerops.LoadEmbeddedSpec(b)
		if err == nil && spec.Stage == packerfactory.StageDistro {
			distro = append(distro, b)
			continue
		}
		rest = append(rest, b)
	}
	return append(distro, rest...)
}

func (a *app) buildAllPackerImages(ctx context.Context, env []string) error {
	bases := getConfiguredPackerBases(a.env)
	if err := packerops.Clean(a.packerDir, "all", bases, a.packerCache, a.out); err != nil {
		return err
	}
	for _, b := range orderPackerBasesByStage(bases) {
		if err := packerops.BuildEmbeddedSpec(ctx, a.root, b, env, a.out); err != nil {
			return err
		}
	}
	return nil
}

func (a *app) buildNamedPackerTarget(ctx context.Context, base string, env []string) error {
	specFile := filepath.Join(a.packerDir, "specs", base+".yaml")
	if _, statErr := os.Stat(specFile); statErr == nil {
		return a.buildPackerSpecFile(ctx, specFile, env)
	}
	targets, err := packerops.ResolveTargets(a.root, base)
	if err != nil {
		return fmt.Errorf("buildPackerImage: unknown Packer base %q: %w", base, err)
	}
	for _, target := range targets {
		spec, err := packerops.LoadSpecFromRoot(a.root, target)
		if err != nil {
			return err
		}
		if err := packerops.CleanArtifact(a.packerDir, spec.OutputSubdir, spec.VMName, a.packerCache, a.out); err != nil {
			return err
		}
		if err := packerops.BuildSpec(ctx, a.root, spec, env, a.out); err != nil {
			return err
		}
	}
	return nil
}

func (a *app) listPackerTargets() error {
	targets, err := packerops.ListAllEmbeddedBases()
	if err != nil {
		return err
	}
	for _, t := range targets {
		a.out.PrintText(t + "\n")
	}
	return nil
}

func (a *app) renderPackerTargets(target string) error {
	targets, err := packerops.ResolveTargets(a.root, target)
	if err != nil {
		return err
	}
	rendered := make([]packerfactory.ImageSpec, 0, len(targets))
	for _, t := range targets {
		spec, err := packerops.LoadSpecFromRoot(a.root, t)
		if err != nil {
			return err
		}
		rendered = append(rendered, spec)
	}
	raw, err := json.MarshalIndent(rendered, "", "  ")
	if err != nil {
		return err
	}
	a.out.PrintText(string(raw) + "\n")
	return nil
}

func appendKVs(target map[string]string, kvs []string) {
	for _, kv := range kvs {
		if k, v, ok := strings.Cut(kv, "="); ok && k != "" {
			target[k] = v
		}
	}
}

func readGuestCredentialEnvThroughProxy(ctx context.Context) ([]string, error) {
	client, err := clusterops.NewBastionClient(os.Getenv)
	if err != nil {
		return nil, err
	}
	return packerops.ReadGuestCredentialEnv(ctx, client)
}

var errVaultProxyEnvironmentMissing = errors.New(`VAULT_ADDR is empty: allow the .envrc with direnv allow, or run eval "$(vault-proxy-env ` + config.VaultProxyIdentity + `)"`)

// Injecting guest VM credentials via PKR_VAR variables avoids direct Vault calls from Packer binaries built
// before Go 1.27, which reject the Vault Proxy ML-DSA-87 certificate chain.
func buildPackerExecutionEnv(ctx context.Context, a *app) ([]string, error) {
	if os.Getenv("VAULT_ADDR") == "" {
		return nil, errVaultProxyEnvironmentMissing
	}
	read := a.readGuestCredentialEnv
	if read == nil {
		read = readGuestCredentialEnvThroughProxy
	}
	credentials, err := read(ctx)
	if err != nil {
		return nil, err
	}
	merged := make(map[string]string)
	appendKVs(merged, os.Environ())
	appendKVs(merged, a.env.Environ())
	appendKVs(merged, credentials)

	out := make([]string, 0, len(merged))
	for k, v := range merged {
		out = append(out, k+"="+v)
	}
	return out, nil
}

const (
	confirmExecutionPrompt = "Type 'Y' or 'y' to confirm execution: "
	operationAbortedMsg    = "Operation aborted by user."
)

func (a *app) confirmExecution() bool {
	if a.out.PromptConfirm(a.in, confirmExecutionPrompt) {
		return true
	}
	a.out.Print(ui.Info, operationAbortedMsg)
	return false
}

func (a *app) purgeLibvirtResources() error {
	if !a.confirmExecution() {
		return nil
	}
	if err := libvirtops.EnsureServices(a.out); err != nil {
		return err
	}
	return libvirtops.Purge(a.out)
}

// Read-only preconditions execute prior to the first confirmation, preventing a partial host purge on configuration errors.
func (a *app) purgeAllInfrastructure(ctx context.Context) error {
	token := os.Getenv("TF_HTTP_PASSWORD")
	if token == "" {
		return terraformops.ErrStateTokenMissing
	}
	states, err := terraformops.ListPurgeableStates(a.terraform, os.Getenv(terraformops.StateBaseEnvKey))
	if err != nil {
		return err
	}
	bastionClient, err := clusterops.NewBastionClient(os.Getenv)
	if err != nil {
		return err
	}
	purgeSpec := vaultops.DefaultBastionPurgeSpec()
	a.out.Print(ui.Step, "Bastion Vault objects to purge (prefix "+purgeSpec.Prefix+"):")
	for _, role := range purgeSpec.KnownAppRoles {
		a.out.Print(ui.Task, "auth/"+purgeSpec.AppRoleMount+"/role/"+role)
	}
	for _, role := range purgeSpec.KnownPKIRoles {
		a.out.Print(ui.Task, purgeSpec.PKIMount+"/roles/"+role)
	}
	if !a.confirmExecution() {
		return nil
	}
	if err := libvirtops.EnsureServices(a.out); err != nil {
		return err
	}
	if err := libvirtops.Purge(a.out); err != nil {
		return err
	}
	if err := sshclientops.Purge(a.home, a.out); err != nil {
		return err
	}
	if err := a.purgeBastionResiduals(ctx, bastionClient, purgeSpec); err != nil {
		return err
	}
	return a.purgeRemoteStates(ctx, token, states)
}

func (a *app) purgeBastionResiduals(ctx context.Context, client *vaultapi.Client, spec vaultops.PurgeSpec) error {
	a.out.Print(ui.Step, "Purging residual Bastion Vault objects...")
	deleted, err := vaultops.PurgeBastionResiduals(ctx, client, spec)
	if err != nil {
		return err
	}
	for _, path := range deleted {
		a.out.Print(ui.OK, "Deleted Bastion Vault object: "+path)
	}
	return nil
}

func (a *app) purgeRemoteStates(ctx context.Context, token string, states []terraformops.RemoteState) error {
	a.out.Print(ui.Step, "GitLab HTTP backend states to delete, with every version of each state:")
	for _, state := range states {
		a.out.Print(ui.Task, state.Layer+": "+state.Address)
	}
	if !a.confirmExecution() {
		return nil
	}
	client := &http.Client{Timeout: 30 * time.Second}
	for _, state := range states {
		if err := terraformops.DeleteRemoteState(ctx, client, token, state); err != nil {
			return err
		}
		a.out.Print(ui.OK, "Deleted the state of "+state.Layer)
	}
	return nil
}

func (a *app) switchStrategy() error {
	a.out.Print(ui.Info, "Switching strategy...")
	a.out.Print(ui.Info, "Cleaning Terraform plugins/cache (keeping state)...")
	_ = os.RemoveAll(filepath.Join(a.terraform, ".terraform"))
	_ = os.Remove(filepath.Join(a.terraform, ".terraform.lock.hcl"))
	a.out.PrintDivider("")

	next := config.StrategyContainer
	if a.env.Get(config.KeyEnvironmentStrategy) == config.StrategyContainer {
		next = config.StrategyNative
	}
	net := config.ComputePackerNetConfig(next, a.out)
	a.env.Set(config.KeyPKRVarNetBridge, net.Bridge)
	a.env.Set(config.KeyPKRVarNetDevice, net.Device)
	a.env.Set(config.KeyEnvironmentStrategy, next)
	if err := a.env.Save(); err != nil {
		return err
	}
	a.out.Print(ui.Info, "Strategy 'ENVIRONMENT_STRATEGY' in .env updated to '"+next+"'.")
	return nil
}

func (a *app) printEnvValue(key string) error {
	value, err := a.env.ResolvePublicValue(key)
	if err != nil {
		return err
	}
	a.out.PrintText(value + "\n")
	return nil
}
