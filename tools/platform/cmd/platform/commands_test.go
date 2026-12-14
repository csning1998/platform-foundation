package main

import (
	"bytes"
	"io"
	"strings"
	"testing"

	"github.com/spf13/cobra"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/ui"
)

// TestTerraformCmd_PassesEveryArgumentToTerraform covers subcommand names such as clean, which would shadow terraform arguments.
func TestTerraformCmd_PassesEveryArgumentToTerraform(t *testing.T) {
	a := &app{}
	cmd := a.terraformCmd()
	if !cmd.DisableFlagParsing {
		t.Error("terraform parses flags, want every argument passed to terraform")
	}
	if cmd.HasSubCommands() {
		t.Errorf("terraform has %d subcommands, want none", len(cmd.Commands()))
	}
	if cmd.RunE == nil {
		t.Error("terraform has no RunE, want the terraform invocation")
	}
}

func TestLayerCmd_RegistersClean(t *testing.T) {
	a := &app{}
	cmd, _, err := a.layerCmd().Find([]string{"clean"})
	if err != nil || cmd.Name() != "clean" {
		t.Fatalf("find clean: command %q, error %v, want command %q", cmd.Name(), err, "clean")
	}
	if cmd.Args == nil || cmd.Args(cmd, []string{"all"}) != nil || cmd.Args(cmd, nil) == nil {
		t.Error("layer clean accepts other than one argument, want exactly one layer or all")
	}
}

func TestHostsCmd_RegistersSyncWithDryRunDefault(t *testing.T) {
	a := &app{}
	cmd, _, err := a.hostsCmd().Find([]string{"sync"})
	if err != nil || cmd.Name() != "sync" {
		t.Fatalf("find sync: command %q, error %v, want command %q", cmd.Name(), err, "sync")
	}
	flag := cmd.Flags().Lookup("apply")
	if flag == nil || flag.DefValue != "false" {
		t.Errorf("hosts sync flag apply = %v, want a flag with default false", flag)
	}
}

func TestClusterCmd_RegistersShellAndStatus(t *testing.T) {
	a := &app{}
	for _, name := range []string{"shell", "status"} {
		t.Run(name, func(t *testing.T) {
			cmd, _, err := a.clusterCmd().Find([]string{name})
			if err != nil || cmd.Name() != name {
				t.Fatalf("find %s: command %q, error %v", name, cmd.Name(), err)
			}
			if cmd.Args == nil || cmd.Args(cmd, []string{"keycloak/frontend"}) != nil || cmd.Args(cmd, nil) == nil ||
				cmd.Args(cmd, []string{"a/b", "c/d"}) == nil {
				t.Errorf("cluster %s accepts other than one target", name)
			}
		})
	}
}

func TestEnvCmd_RegistersGet(t *testing.T) {
	a := &app{}
	cmd, _, err := a.envCmd().Find([]string{"get"})
	if err != nil || cmd.Name() != "get" {
		t.Fatalf("find get: command %q, error %v", cmd.Name(), err)
	}
	if cmd.Args == nil || cmd.Args(cmd, []string{"BASTION_VAULT_ADDR"}) != nil || cmd.Args(cmd, nil) == nil {
		t.Error("env get accepts other than one key")
	}
	if !isBootstrapRequired(cmd) {
		t.Error("env get skips the bootstrap, want the .env which the bootstrap creates on a new workstation")
	}
}

// TestResolveBootstrapPrinter_DirectsOutputBasedOnStdoutPayload covers command substitution, which captures every line on standard output.
func TestResolveBootstrapPrinter_DirectsOutputBasedOnStdoutPayload(t *testing.T) {
	a := &app{}
	get, _, err := a.envCmd().Find([]string{"get"})
	if err != nil {
		t.Fatalf("find env get: %v", err)
	}
	cases := []struct {
		name      string
		cmd       *cobra.Command
		wantOnOut bool
	}{
		{"env get", get, false},
		{"env", a.envCmd(), true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			var out, errOut bytes.Buffer
			resolveBootstrapPrinter(c.cmd, ui.New(&out, &errOut)).Print(ui.Info, "bootstrap message")
			if (out.Len() > 0) != c.wantOnOut {
				t.Errorf("bootstrap message on out = %q, errOut = %q, want on out %v", out.String(), errOut.String(), c.wantOnOut)
			}
		})
	}
}

// TestIsBootstrapRequired_IdentifiesCommandsRequiringBootstrap covers terraform, hosts sync, and cluster, which MUST leave .env untouched.
func TestIsBootstrapRequired_IdentifiesCommandsRequiringBootstrap(t *testing.T) {
	a := &app{}
	findSubcommand := func(parent func() *cobra.Command, name string) func(t *testing.T) *cobra.Command {
		return func(t *testing.T) *cobra.Command {
			t.Helper()
			cmd, _, err := parent().Find([]string{name})
			if err != nil || cmd.Name() != name {
				t.Fatalf("find %s: command %q, error %v", name, cmd.Name(), err)
			}
			return cmd
		}
	}
	cases := []struct {
		name string
		cmd  func(t *testing.T) *cobra.Command
		want bool
	}{
		{"terraform", func(*testing.T) *cobra.Command { return a.terraformCmd() }, false},
		{"layer clean", findSubcommand(a.layerCmd, "clean"), true},
		{"hosts sync", findSubcommand(a.hostsCmd, "sync"), false},
		{"cluster shell", findSubcommand(a.clusterCmd, "shell"), false},
		{"cluster status", findSubcommand(a.clusterCmd, "status"), false},
		{"__complete", func(*testing.T) *cobra.Command { return &cobra.Command{Use: "__complete"} }, false},
		{"__completeNoDesc", func(*testing.T) *cobra.Command { return &cobra.Command{Use: "__completeNoDesc"} }, false},
		{"completion", func(*testing.T) *cobra.Command { return &cobra.Command{Use: "completion"} }, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			got := isBootstrapRequired(c.cmd(t))
			if got != c.want {
				t.Errorf("isBootstrapRequired(%s) = %v, want %v", c.name, got, c.want)
			}
		})
	}
}

func TestPackerCmd_RegistersBaseCompletion(t *testing.T) {
	a := &app{}
	packer := a.packerCmd()

	for _, sub := range []string{"build", "clean"} {
		t.Run(sub, func(t *testing.T) {
			cmd, _, err := packer.Find([]string{sub})
			if err != nil || cmd.Name() != sub {
				t.Fatalf("find %s: command %q, error %v", sub, cmd.Name(), err)
			}
			if cmd.ValidArgsFunction == nil {
				t.Fatalf("packer %s ValidArgsFunction is nil, want embedded base completion", sub)
			}
		})
	}
}

func TestCompletePackerBase_ListsEmbeddedBases(t *testing.T) {
	got, directive := completePackerBase(nil, nil, "")
	if directive != cobra.ShellCompDirectiveNoFileComp {
		t.Errorf("directive = %v, want ShellCompDirectiveNoFileComp", directive)
	}
	if len(got) < 12 {
		t.Errorf("got %d completions (%v), want at least 12 embedded bases", len(got), got)
	}
}

func TestCompletePackerBase_FiltersByPrefix(t *testing.T) {
	const prefix = "services/ubuntu/26.04/baremetal/"
	got, directive := completePackerBase(nil, nil, prefix)
	if directive != cobra.ShellCompDirectiveNoFileComp {
		t.Errorf("directive = %v, want ShellCompDirectiveNoFileComp", directive)
	}
	if len(got) == 0 {
		t.Fatalf("prefix filter %q returned empty, want matching embedded bases", prefix)
	}
	for _, item := range got {
		if !strings.HasPrefix(item, prefix) {
			t.Errorf("filtered item %q does not match prefix %q", item, prefix)
		}
	}
}

func TestCompletePackerBase_StopsAfterFirstArg(t *testing.T) {
	got, directive := completePackerBase(nil, []string{"distro/ubuntu/ubuntu-24.04"}, "")
	if len(got) != 0 || directive != cobra.ShellCompDirectiveNoFileComp {
		t.Errorf("second arg completion = (%v, %v), want (nil, NoFileComp)", got, directive)
	}
}

func TestPackerCmd_ExecutesBuildAndClean(t *testing.T) {
	a, out := newOperationsApp(t, "")
	cleanCmd := a.packerCmd()
	cleanCmd.SetOut(io.Discard)
	cleanCmd.SetErr(io.Discard)
	cleanCmd.SetArgs([]string{"clean", "distro/ubuntu/ubuntu-24.04"})
	if err := cleanCmd.Execute(); err != nil {
		t.Fatalf("packer clean: %v", err)
	}

	listCmd := a.packerCmd()
	listCmd.SetOut(io.Discard)
	listCmd.SetErr(io.Discard)
	listCmd.SetArgs([]string{"list"})
	if err := listCmd.Execute(); err != nil {
		t.Fatalf("packer list: %v", err)
	}
	if !strings.Contains(out.String(), "services/ubuntu/26.04/baremetal/baremetal-vault") {
		t.Errorf("packer list output missing baremetal-vault: %q", out.String())
	}

	out.Reset()
	renderCmd := a.packerCmd()
	renderCmd.SetOut(io.Discard)
	renderCmd.SetErr(io.Discard)
	renderCmd.SetArgs([]string{"render", "services/ubuntu/26.04/baremetal/baremetal-vault"})
	if err := renderCmd.Execute(); err != nil {
		t.Fatalf("packer render: %v", err)
	}
	if !strings.Contains(out.String(), `"ansible_group": "baremetal-vault"`) {
		t.Errorf("packer render output missing ansible_group: %q", out.String())
	}

	t.Setenv("VAULT_ADDR", "")
	buildCmd := a.packerCmd()
	buildCmd.SetOut(io.Discard)
	buildCmd.SetErr(io.Discard)
	buildCmd.SetArgs([]string{"build", "distro/ubuntu/ubuntu-24.04"})
	if err := buildCmd.Execute(); err == nil {
		t.Fatal("packer build without VAULT_ADDR = nil, want error")
	}

	badRender := a.packerCmd()
	badRender.SetOut(io.Discard)
	badRender.SetErr(io.Discard)
	badRender.SetArgs([]string{"render", "nonexistent/target"})
	if err := badRender.Execute(); err == nil {
		t.Fatal("packer render nonexistent target = nil, want error")
	}
}
