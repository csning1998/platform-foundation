# platform-foundation Rules

- Deployment MUST rely on `terraform plan`/`apply` (using `./platform terraform` solely for JWT-SVID injection on operator layers and already-authorized destroy hooks). Non-Terraform manual CLI commands (`kubectl`, `flux`) MUST NOT be required in repeatable build or destroy cycles.
- Subordinate per-cluster Flux manifests MUST be colocated under `terraform/layers/<owning-layer>/flux/` rather than a detached top-level `flux/` directory.
- Naming for Flux integration across layers MUST omit filler `sync` suffixes (use `flux_config`, `flux.tf`, `output "flux"`, and `output "flux_pull_secret"` aligned with sibling layers).
- For `spire-child`, runtime layering follows the three-layer precedent of `platform-harbor-upstream-addons`: `platform-spire-child` (bare Talos, `skip_kubernetes_checks = true`), `platform-spire-child-addons` (official `helm_release` for `cilium` and `cert-manager` with `wait = true`), and `provision-spire-child` (official `hashicorp/kubernetes` `kubernetes_manifest` plus `spire-crds` and `spire-nested`).
- Existing third-party usage of `gavinbunney/kubectl` in `calico-felix-config` does not authorize introducing `gavinbunney/kubectl` into new or refactored layers.
