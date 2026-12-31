package main

import (
	"context"
	"net/http"
	"os"
	"path/filepath"
	"time"

	"github.com/spf13/cobra"

	"gitlab.com/csning1998-lab/parent-group-governance/tools/governance/pkg/stateaudit"
	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/terraformops"
)

const stateAuditMenuLabel = "Audit Terraform States for Confidential Values"

func (a *app) stateAuditCmd() *cobra.Command {
	cmd := stateaudit.NewCommand(a.resolveStateAuditConfig)
	cmd.Aliases = []string{"audit-state"}
	cmd.Annotations = map[string]string{annotationSkipBootstrap: "true"}
	return cmd
}

// resolveStateAuditConfig derives HTTP backend URLs from GITLAB_TERRAFORM_STATE_BASE because layer backend blocks stay empty.
func (a *app) resolveStateAuditConfig(history bool) (stateaudit.Config, error) {
	username, password := os.Getenv("TF_HTTP_USERNAME"), os.Getenv("TF_HTTP_PASSWORD")
	if username == "" || password == "" {
		return stateaudit.Config{}, stateaudit.ErrCredentialsMissing
	}
	remoteStates, err := terraformops.ListRemoteStates(a.terraform, os.Getenv(terraformops.StateBaseEnvKey))
	if err != nil {
		return stateaudit.Config{}, err
	}
	layers := make([]stateaudit.Layer, 0, len(remoteStates))
	for _, st := range remoteStates {
		layers = append(layers, stateaudit.Layer{Name: st.Layer, Address: st.Address})
	}
	ignores, err := stateaudit.LoadIgnores(filepath.Join(a.terraform, stateaudit.IgnoreFileName))
	if err != nil {
		return stateaudit.Config{}, err
	}
	detector, err := stateaudit.NewGitleaksDetector()
	if err != nil {
		return stateaudit.Config{}, err
	}
	return stateaudit.Config{
		Layers:   layers,
		Source:   stateaudit.HTTPSource{Client: &http.Client{Timeout: 30 * time.Second}, Username: username, Password: password},
		Detector: detector,
		Ignores:  ignores,
		History:  history,
	}, nil
}

func (a *app) runStateAuditMenu(ctx context.Context) error {
	cfg, err := a.resolveStateAuditConfig(true)
	if err != nil {
		return err
	}
	return stateaudit.Run(ctx, cfg, os.Stdout)
}
