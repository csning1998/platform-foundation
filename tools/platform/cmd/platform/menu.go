package main

import (
	"context"
	"path/filepath"
	"strings"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/clusterops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/packerops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/vaultops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

type menuOption struct {
	label string
	run   func(ctx context.Context) error
}

func (a *app) buildMainMenuOptions() []menuOption {
	return []menuOption{
		{"[Downstream] Unseal Downstream Vault via Ansible", func(ctx context.Context) error { return a.unsealDownstreamVault(ctx) }},
		{"Generate SSH Key", func(ctx context.Context) error { return a.sshKeygenMenu() }},
		{"Verify IaC Environment", func(ctx context.Context) error { return a.verifyEnvironment() }},
		{"Execute Hypervisor Configuration via Ansible", func(ctx context.Context) error { return a.runHypervisorPlaybook(ctx) }},
		{"Build Packer Base Image", func(ctx context.Context) error { return a.packerMenu(ctx) }},
		{"Verify Guest VM Connectivity via SSH", func(ctx context.Context) error { return a.sshVerifyMenu() }},
		{stateAuditMenuLabel, func(ctx context.Context) error { return a.runStateAuditMenu(ctx) }},
		{"Switch Environment Strategy", func(ctx context.Context) error { return a.switchStrategy() }},
		{"Purge All Packer Artifacts", func(ctx context.Context) error { return a.purgeAllPackerArtifacts() }},
		{"Purge All Infrastructure Resources (Libvirt + Terraform)", func(ctx context.Context) error { return a.purgeAllInfrastructure(ctx) }},
		{"Quit", nil},
	}
}

// runMenu returns after dispatching the first valid selection. An invalid selection re-prompts instead of exiting.
func (a *app) runMenu(ctx context.Context) error {
	options := a.buildMainMenuOptions()

	a.out.Print(ui.Info, "======= Platform Management Executor =======")
	a.printEnvironmentBanner()
	a.out.PrintDivider("")

	packerBases, err := packerops.ListAllEmbeddedBases()
	if err != nil {
		return err
	}
	env, err := config.BootstrapEnv(a.root, packerBases, a.terraform, a.out)
	if err != nil {
		return err
	}
	a.env = env

	a.printVaultStatusBanner(ctx)

	labels := make([]string, len(options))
	for i, opt := range options {
		labels[i] = opt.label
	}

	for {
		index, ok := a.out.PromptSelect(a.in, "Please select an action:", labels)
		if !ok {
			a.out.Print(ui.Error, "Invalid option")
			continue
		}
		chosen := options[index]
		if chosen.run == nil {
			a.out.Print(ui.Info, "Exiting.")
			return nil
		}
		return chosen.run(ctx)
	}
}

// printEnvironmentBanner reads root/.env directly since a.env remains unpopulated at this point.
func (a *app) printEnvironmentBanner() {
	strategy := config.StrategyNative
	if peeked, err := config.Load(filepath.Join(a.root, ".env")); err == nil {
		if s := peeked.Get(config.KeyEnvironmentStrategy); s != "" {
			strategy = s
		}
	}
	a.out.Print(ui.Info, "Environment: "+strings.ToUpper(strategy))
	if strategy == config.StrategyContainer {
		a.out.Print(ui.Info, "Engine: PODMAN")
	}
}

// printVaultStatusBanner reports the state of the Bastion Vault and the Downstream Vault.
func (a *app) printVaultStatusBanner(ctx context.Context) {
	a.out.PrintDivider("")

	bastion := vaultops.InspectBastionStatus(ctx, a.newVaultPaths())
	switch {
	case !bastion.Reachable:
		a.out.Print(ui.Error, "Bastion Vault: Stopped")
	case !bastion.Initialized:
		a.out.Print(ui.Warn, "Bastion Vault: Running (Not Initialized)")
	case bastion.Sealed:
		a.out.Print(ui.Warn, "Bastion Vault: Running (Sealed)")
	default:
		a.out.Print(ui.OK, "Bastion Vault: Running (Unsealed)")
	}

	tenantsLayerDir := filepath.Join(a.terraform, "layers", config.DownstreamVaultTenantsLayer)
	coordinates, err := clusterops.ReadCoordinates(ctx, tenantsLayerDir)
	if err != nil {
		a.out.Print(ui.Warn, "Downstream Vault: Unknown (the outputs of "+filepath.Base(tenantsLayerDir)+" are unreadable)")
	} else {
		downstream := vaultops.InspectStatusAt(ctx, coordinates.Address, coordinates.CACertPath)
		switch {
		case !downstream.Reachable:
			a.out.Print(ui.Error, "Downstream Vault: Stopped or Unreachable")
		case downstream.Sealed:
			a.out.Print(ui.Warn, "Downstream Vault: Running (Sealed)")
		default:
			a.out.Print(ui.OK, "Downstream Vault: Running (Unsealed)")
		}
	}

	a.out.PrintDivider("")
}

func (a *app) sshKeygenMenu() error {
	name := a.out.PromptInput(a.in, "Enter the desired key name (default: id_ed25519_"+config.ProjectCode+"): ", "id_ed25519_"+config.ProjectCode)
	overwrite := true // The y/n overwrite prompt of the legacy bash script already gates entry to this path.
	return a.generateSSHKey(name, overwrite)
}

func (a *app) sshVerifyMenu() error {
	if !a.out.PromptConfirm(a.in, "Do you want to Verify Guest VM Connectivity via SSH connections? (y/n): ") {
		a.out.Print(ui.Info, "Skipping SSH verification.")
		return nil
	}
	return a.verifySSHConnectivity()
}

func (a *app) packerMenu(ctx context.Context) error {
	for {
		a.out.Print(ui.Info, "Select Packer category to build:")
		a.out.PrintDivider("")

		category, ok := a.out.PromptSelect(a.in, "Select a category:", []string{
			"Base OS Layers", "Service Layers", "Build ALL", "Back to Main Menu",
		})
		if !ok {
			a.out.Print(ui.Error, "Invalid option")
			continue
		}

		switch category {
		case 0:
			if done, err := a.packerCategoryMenu(ctx, "distro", "Base OS Images"); done {
				return err
			}
		case 1:
			if done, err := a.packerCategoryMenu(ctx, "services", "Service Images"); done {
				return err
			}
		case 2:
			return a.packerBuildAllMenu(ctx)
		case 3:
			return nil
		}
	}
}

// packerCategoryMenu reports done=true once a build ran or navigation exited since the loop of the caller stops on that signal.
func (a *app) packerCategoryMenu(ctx context.Context, subDir, title string) (done bool, err error) {
	bases, err := a.resolveCategoryBases(subDir)
	if err != nil {
		return true, err
	}

	labels := append(append([]string{}, bases...), "Build ALL in "+title, "Back")
	index, ok := a.out.PromptSelect(a.in, "Select "+title+":", labels)
	if !ok {
		a.out.Print(ui.Error, "Invalid option")
		return false, nil
	}

	switch {
	case index == len(labels)-1: // Back
		return false, nil
	case index == len(labels)-2: // Build ALL in <title>
		return true, a.buildCategoryPackerImages(ctx, subDir, bases)
	default:
		return true, a.buildPackerImage(ctx, bases[index])
	}
}

func (a *app) resolveCategoryBases(subDir string) ([]string, error) {
	if subDir == "distro" {
		return packerops.ListEmbeddedSpecs(packerfactory.StageDistro)
	}
	return packerops.ListEmbeddedSpecs(packerfactory.StageServices)
}

func (a *app) buildCategoryPackerImages(ctx context.Context, subDir string, bases []string) error {
	if subDir == "distro" {
		if err := packerops.Clean(a.packerDir, "all", nil, a.packerCache, a.out); err != nil {
			return err
		}
	}
	env, err := buildPackerExecutionEnv(ctx, a)
	if err != nil {
		return err
	}
	for _, b := range bases {
		if err := packerops.Clean(a.packerDir, b, nil, a.packerCache, a.out); err != nil {
			return err
		}
		if err := packerops.BuildEmbeddedSpec(ctx, a.root, b, env, a.out); err != nil {
			return err
		}
	}
	return nil
}

func (a *app) packerBuildAllMenu(ctx context.Context) error {
	if err := packerops.Clean(a.packerDir, "all", getConfiguredPackerBases(a.env), a.packerCache, a.out); err != nil {
		return err
	}

	env, err := buildPackerExecutionEnv(ctx, a)
	if err != nil {
		return err
	}

	distro, err := packerops.ListEmbeddedSpecs(packerfactory.StageDistro)
	if err != nil {
		return err
	}
	services, err := packerops.ListEmbeddedSpecs(packerfactory.StageServices)
	if err != nil {
		return err
	}

	for _, b := range append(distro, services...) {
		if err := packerops.BuildEmbeddedSpec(ctx, a.root, b, env, a.out); err != nil {
			return err
		}
	}
	return nil
}
