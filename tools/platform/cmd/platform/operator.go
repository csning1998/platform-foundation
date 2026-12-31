package main

import (
	"cmp"
	"context"
	"fmt"
	"os"
	"syscall"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/operatorops"
)

// Replacing the current process via exec ensures the JWT-SVID in the environment is exposed to terraform alone.
func (a *app) runLayerTerraform(ctx context.Context, args []string) error {
	layerDir, err := os.Getwd()
	if err != nil {
		return fmt.Errorf("terraform: %w", err)
	}
	ownerCode, err := a.currentOwnerCode()
	if err != nil {
		return fmt.Errorf("terraform: %w", err)
	}
	cfg := operatorops.Config{
		WrapperDir: cmp.Or(a.operatorWrapperDir, operatorops.DefaultWrapperDir),
		OwnerCode:  ownerCode,
	}
	inv, err := operatorops.PrepareTerraform(ctx, cfg, layerDir, args, os.Environ())
	if err != nil {
		return err
	}
	execFn := a.execTerraform
	if execFn == nil {
		execFn = syscall.Exec
	}
	if err := execFn(inv.Path, inv.Args, inv.Env); err != nil {
		return fmt.Errorf("terraform: exec %s: %w", inv.Path, err)
	}
	return nil
}
