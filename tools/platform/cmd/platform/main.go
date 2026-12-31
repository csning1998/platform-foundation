// Package main provides the platform CLI for infrastructure management across Vault, Packer, Terraform,
// SSH, and libvirt. Invocation without arguments launches the interactive management menu.
package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"

	"github.com/spf13/cobra"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/config"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/packerops"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
)

// app maintains filesystem paths and bootstrapped environment configuration for CLI operations.
// Resolves root and home directories at initialization to pass explicit parameters to internal packages.
type app struct {
	root             string
	home             string
	packerDir        string
	packerCache      string
	terraform        string
	bastionVaultAddr string
	ansibleDir       string
	env              *config.Env
	out              *ui.Printer
	in               *bufio.Reader

	// readGuestCredentialEnv replaces the read of the guest VM credentials through the Vault Proxy when set.
	readGuestCredentialEnv     func(context.Context) ([]string, error)
	readHypervisorMSSClampCIDR func(context.Context) (string, error)
	resolveOwnerCode           func() (string, error)
	operatorWrapperDir         string
	execTerraform              func(string, []string, []string) error
}

func (a *app) currentOwnerCode() (string, error) {
	if a.resolveOwnerCode != nil {
		return a.resolveOwnerCode()
	}
	// Match foundation-libvirt-resources owner_code instead of the host Unix username.
	return config.ProjectCode, nil
}

func main() {
	os.Exit(execute())
}

// resolveProjectRoot anchors root resolution to .git, independent of the invoking subdirectory.
func resolveProjectRoot(start string) (string, error) {
	dir := start
	for {
		_, err := os.Stat(filepath.Join(dir, ".git"))
		if err == nil {
			return dir, nil
		}
		if !errors.Is(err, fs.ErrNotExist) {
			return "", fmt.Errorf("stat %s: %w", filepath.Join(dir, ".git"), err)
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", fmt.Errorf("no .git entry found from %s upward", start)
		}
		dir = parent
	}
}

// annotationSkipBootstrap marks a command which runs inside a layer directory and leaves .env untouched.
const annotationSkipBootstrap = "gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/skip-bootstrap"

// annotationStdoutPayload marks a command whose standard output contains a value which a caller captures.
const annotationStdoutPayload = "gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/stdout-payload"

// resolveBootstrapPrinter returns the printer of the .env bootstrap of cmd, which writes to the error stream when
// the standard output of cmd contains a payload.
func resolveBootstrapPrinter(cmd *cobra.Command, out *ui.Printer) *ui.Printer {
	if cmd.Annotations[annotationStdoutPayload] == "true" {
		return out.Diagnostic()
	}
	return out
}

// isBootstrapRequired reports whether cmd needs the .env bootstrap before the run of cmd.
func isBootstrapRequired(cmd *cobra.Command) bool {
	if cmd.Annotations[annotationSkipBootstrap] == "true" {
		return false
	}
	switch cmd.Name() {
	case "__complete", "__completeNoDesc", "completion":
		return false
	}
	return cmd.Parent() == nil || cmd.Parent().Name() != "completion"
}

func (a *app) bootstrapCommandEnv(cmd *cobra.Command) error {
	packerBases, err := packerops.ListAllEmbeddedBases()
	if err != nil {
		return err
	}
	env, err := config.BootstrapEnv(a.root, packerBases, a.terraform, resolveBootstrapPrinter(cmd, a.out))
	if err != nil {
		return err
	}
	a.env = env
	return nil
}

func execute() int {
	out := ui.New(os.Stdout, os.Stderr)

	cwd, err := os.Getwd()
	if err != nil {
		out.Print(ui.Fatal, err.Error())
		return 1
	}
	root, err := resolveProjectRoot(cwd)
	if err != nil {
		out.Print(ui.Fatal, err.Error())
		return 1
	}
	home, err := os.UserHomeDir()
	if err != nil {
		out.Print(ui.Fatal, err.Error())
		return 1
	}

	a := &app{
		root:        root,
		home:        home,
		packerDir:   filepath.Join(root, "packer"),
		packerCache: filepath.Join(home, ".cache", "packer"),
		terraform:   filepath.Join(root, "terraform"),
		ansibleDir:  filepath.Join(root, "ansible"),
		out:         out,
		in:          bufio.NewReader(os.Stdin),
	}

	var rootCmd *cobra.Command
	rootCmd = &cobra.Command{
		Use:           "platform",
		Short:         "IaC-driven Internal Developer Platform for " + config.ProjectCode,
		SilenceUsage:  true,
		SilenceErrors: true,
		PersistentPreRunE: func(cmd *cobra.Command, args []string) error {
			if cmd == rootCmd || !isBootstrapRequired(cmd) {
				// runMenu bootstraps itself after printing the title banner.
				return nil
			}
			return a.bootstrapCommandEnv(cmd)
		},
		RunE: func(cmd *cobra.Command, args []string) error {
			return a.runMenu(cmd.Context())
		},
	}

	rootCmd.AddCommand(
		a.vaultCmd(),
		a.sshCmd(),
		a.envCmd(),
		a.packerCmd(),
		a.terraformCmd(),
		a.layerCmd(),
		a.stateAuditCmd(),
		a.hostsCmd(),
		a.clusterCmd(),
		a.libvirtCmd(),
		a.strategyCmd(),
	)

	if err := rootCmd.Execute(); err != nil {
		out.Print(ui.Error, err.Error())
		return 1
	}
	return 0
}
