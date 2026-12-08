package clusterops

import (
	"context"
	"errors"
	"os"
	"path/filepath"

	vaultapi "github.com/hashicorp/vault/api"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/internal/operatorops"
)

const (
	kubeconfigName  = "kubeconfig"
	talosconfigName = "talosconfig"
)

type Workstation struct {
	TenantsLayerDir string
	Operator        operatorops.Config
	Getenv          func(string) string
}

type Session struct {
	Target   operatorops.OperatorSubject
	Dir      string
	Nodes    []string
	NodesErr error
}

func (s Session) KubeconfigPath() string { return filepath.Join(s.Dir, kubeconfigName) }

func (w Workstation) OpenSession(ctx context.Context, arg string) (Session, error) {
	target, err := ParseTarget(arg)
	if err != nil {
		return Session{}, err
	}
	coordinates, err := ReadCoordinates(ctx, w.TenantsLayerDir)
	if err != nil {
		return Session{}, err
	}
	cred, err := w.ReadTargetCredential(ctx, coordinates, target)
	if err != nil {
		return Session{}, err
	}
	return w.CreateSession(ctx, target, cred)
}

// ReadTargetCredential keeps the Downstream Vault token scoped to this process, exposing only the rendered cluster files to the operator session.
func (w Workstation) ReadTargetCredential(ctx context.Context, coordinates Coordinates, target operatorops.OperatorSubject) (Credential, error) {
	op, err := coordinates.ResolveOperator(target)
	if err != nil {
		return Credential{}, err
	}
	client, err := w.loginClusterVault(ctx, coordinates, target, op)
	if err != nil {
		return Credential{}, err
	}
	return ReadCredential(ctx, client, op.ClusterConfig)
}

func (w Workstation) loginClusterVault(ctx context.Context, coordinates Coordinates, target operatorops.OperatorSubject, op Operator) (*vaultapi.Client, error) {
	if op.ClusterConfig.Vault == "bastion" {
		return NewBastionClient(w.Getenv)
	}
	jwt, err := operatorops.FetchJWT(ctx, operatorops.ResolveWrapperPath(w.Operator, target),
		"-spiffeID", operatorops.FormatOperatorSPIFFEPath(w.Operator.OwnerCode, target))
	if err != nil {
		return nil, err
	}
	return LoginDownstream(ctx, coordinates.Address, coordinates.CACertPath, op, jwt)
}

// CreateSession proceeds without node endpoints when the Kubernetes API is unreachable, allowing direct talosctl recovery against the cluster.
func (w Workstation) CreateSession(ctx context.Context, target operatorops.OperatorSubject, cred Credential) (Session, error) {
	dir, err := CreateSessionDir(ResolveRuntimeDir(w.Getenv))
	if err != nil {
		return Session{}, err
	}
	session, err := writeSessionFiles(ctx, Session{Target: target, Dir: dir}, cred)
	if err != nil {
		return Session{}, errors.Join(err, os.RemoveAll(dir))
	}
	return session, nil
}

func writeSessionFiles(ctx context.Context, session Session, cred Credential) (Session, error) {
	_, err := WriteSessionFile(session.Dir, kubeconfigName, cred.Kubeconfig)
	if err != nil {
		return session, err
	}
	session.Nodes, session.NodesErr = ListNodeAddresses(ctx, session.KubeconfigPath())
	talosconfig := RenderTalosconfig(session.Target, session.Nodes, cred)
	_, err = WriteSessionFile(session.Dir, talosconfigName, []byte(talosconfig))
	return session, err
}
