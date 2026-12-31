# SPIRE Child Destroy Cleanup Runbook

This runbook documents the exact shell commands required when tearing down `provision-spire-child` under `spiffe/helm-charts-hardened` chart `spire-nested` `0.30.2`, together with the upstream defects explaining why each object is removed or scaled from `./platform cluster shell spire/child`.

## Section 1. Upstream Defect and Design Boundary

### Item A. Affected Chart Defects

Three defects exist in the upstream `spire-nested` `0.30.2` pre-delete hooks (verified also in `0.31.2`):

- `charts/spire-server/templates/pre-delete-hook.yaml`
    - Line 101 swaps `app.kubernetes.io/instance` and `app.kubernetes.io/name`, matching zero pods and exiting `0` immediately.
    - Lines 81 through 87 invoke `kubectl delete -n spire-server statefulset spire-internal-server --wait` without `--cascade=foreground` and without `--ignore-not-found`.
- `charts/spiffe-oidc-discovery-provider/templates/pre-delete-hook.yaml`
    - Lines 72 through 78 invoke `kubectl delete -n spire-server deployment spiffe-oidc-discovery-provider --wait` without `--cascade=foreground` and without `--ignore-not-found`.

Because Helm uninstall deletes `CSIDriver/upstream.csi.spiffe.io` and the `spiffe-csi-driver-upstream` DaemonSet before `spire-internal-server-0` finishes shutting down, kubelet fails to unmount the ephemeral `upstream-agent` CSI volume with `driver name upstream.csi.spiffe.io not found in the list of registered CSI drivers`. The stuck pod leaves `Namespace/spire-server` in `Terminating` until `kubernetes_namespace_v1.spire_server` hits its 5 minute timeout.

### Item B. Prohibition of Hidden Wrapper Workarounds

The repository MUST NOT embed automatic `kubectl delete` hooks inside `./platform` (`drain.go` was removed). Pre-deleting those workloads inside Go masked the upstream defect and triggered a second failure (`BackoffLimitExceeded` on `spiffe-oidc-discovery-provider-pre-delete` because the upstream hook lacks `--ignore-not-found`). `provision-spire-child` sets `global.deleteHooks.enabled = false` in `helm_release.spire_nested` and documents manual shell cleanup here until upstream releases a fix.

## Section 2. Shell Cleanup Procedures

### Item A. Pre-Destroy Workload Stop (`global.deleteHooks.enabled = false`)

Open a session with `direnv exec . ./platform cluster shell spire/child` from `platform-foundation/` before running `terraform destroy` in `provision-spire-child`. Scaling to zero stops both CSI-consuming pods and unmounts their volumes while `upstream.csi.spiffe.io` and `csi.spiffe.io` remain registered.

- Objects scaled to zero
    - `statefulset/spire-internal-server` in `spire-server` (mounts ephemeral CSI volume `upstream-agent` from `upstream.csi.spiffe.io`)
    - `deployment/spiffe-oidc-discovery-provider` in `spire-server` (mounts CSI bundle volume from `csi.spiffe.io`)

```bash
kubectl -n spire-server scale statefulset spire-internal-server --replicas=0
kubectl -n spire-server scale deployment spiffe-oidc-discovery-provider --replicas=0
kubectl -n spire-server wait --for=delete pod -l app.kubernetes.io/instance=spire --timeout=120s
```

### Item B. Recovery from Stuck `Terminating` Namespace

If `helm uninstall` already removed `CSIDriver/upstream.csi.spiffe.io` while `spire-internal-server-0` was still running, kubelet retries `UnmountVolume.TearDown` indefinitely. Force-delete the exited pod inside `./platform cluster shell spire/child` and confirm `spire-server` disappears before re-running `terraform destroy`.

- Object force-deleted
    - `pod/spire-internal-server-0` in `spire-server` (already exited with `exitCode` `0` and blocked solely on the unregistered CSI driver unmount)

```bash
kubectl -n spire-server delete pod spire-internal-server-0 --force --grace-period=0
kubectl get ns spire-server
```

If the Talos node will be reused rather than destroyed, reboot the affected node via `talosctl reboot` after `spire-server` disappears to clear the orphaned kubelet CSI mountpoint directory.

### Item C. Recovery from Stuck Pre-Delete Hook Job

When uninstalling a legacy release that still has `global.deleteHooks.enabled = true` after workloads were already deleted externally, clear the failed hook Job and remove the Helm release record before finishing `terraform destroy`.

- Objects removed
    - `job/spiffe-oidc-discovery-provider-pre-delete` in `spire-server` (fails with `NotFound` and `BackoffLimitExceeded`)
    - `job/spire-internal-server-pre-delete` in `spire-server` (fails with `NotFound` when the StatefulSet was already deleted)
    - Helm release `spire` in `spire-server` (uninstalled with `--no-hooks` only when tearing down the cluster)

```bash
kubectl -n spire-server delete job spiffe-oidc-discovery-provider-pre-delete spire-internal-server-pre-delete --ignore-not-found=true
helm -n spire-server uninstall spire --no-hooks --wait
```

## Section 3. Retirement Criteria

Remove this runbook procedure and restore `global.deleteHooks.enabled = true` in `terraform/layers/provision-spire-child/main.tf` once an upstream `spiffe/helm-charts-hardened` release fixes the swapped label selector in `spire-server/templates/pre-delete-hook.yaml` and adds `--cascade=foreground` plus `--ignore-not-found` to both pre-delete hooks.
