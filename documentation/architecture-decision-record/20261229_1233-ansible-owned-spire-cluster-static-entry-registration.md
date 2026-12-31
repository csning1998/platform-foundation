# ADR: Ansible Ownership of SPIRE ClusterStaticEntry Registration

## Section 1. Executive Summary and Final Verdict

1. As of 2026-12-29, registration and lifecycle management of owner scoped `ClusterStaticEntry` custom resources on the SPIRE Child cluster are assigned exclusively to Ansible.
2. Splitting `ClusterStaticEntry` reconciliation into Terraform creates executor fragmentation across two orchestrators. Ansible already executes `x509pop` certificate issuance, `spire-agent` setup, and workload attestation.
3. A shared Ansible role in `csning1998.platform_foundation` will own `ClusterStaticEntry` reconciliation via the Kubernetes API using short lived owner JWT-SVID authentication and server side apply semantics.
4. Terraform does not track `ClusterStaticEntry` objects in state under this decision. Consequently, Terraform removal operations do not delete retired entries automatically, and explicit Ansible decommissioning steps MUST delete unused custom resources.

## Section 2. Technical Rationale and Architectural Design

### Item A. Constraint of the Single Executor Boundary

Deploying a non Kubernetes virtual machine with SPIRE Child workload identity requires four sequential actions. First, the owner identity registers one node alias `ClusterStaticEntry` selecting `x509pop:subject:cn:<cn>` and one workload `ClusterStaticEntry` under that alias. Second, the host obtains an `x509pop` leaf certificate from the Downstream Vault mount `pki-spire-node`. Third, `spire-agent` starts against the Child server endpoint and attests the node. Fourth, `spiffe-helper` retrieves the workload JWT-SVID for Downstream Vault authentication.

Ansible executes the second, third, and fourth actions inside one convergence play. Placing the first action inside Terraform splits one atomic identity bootstrap across two execution planes. When a playbook runs again after a node replacement or a configuration drift event, Ansible cannot verify that the active certificate common name matches the registered `ClusterStaticEntry` objects unless Terraform also runs in sequence.

### Item B. Controller Manager Class Selection

Chart `spire-nested` version `0.30.2` enables `clusterStaticEntries` reconciliation for `internal-spire-server`. The chart defaults `controllerManager.watchClassless` to `false` and computes `controllerManager.className` as `<Release.Namespace>-<Release.Name>`, which evaluates to `spire-server-spire`.

Every `ClusterStaticEntry` created by Ansible MUST declare `spec.className` matching the value published at `registry/platform/spire-child/endpoints` under key `controller_manager_class_name`. Entries omitting `spec.className` remain unreconciled with a `null` status and prevent `spiffe-helper` from receiving a workload identity.

### Item C. API Transport and Role Placement

The `ClusterStaticEntry` registration flow authenticates to the Child Kubernetes API with a short lived JWT-SVID issued by the owner `spire-fetch-*` wrapper for the Child API audience. Admission policy `spire-owner-registration` restricts each owner group to its own SPIFFE ID prefix and `x509pop` subject common name prefix.

Direct HTTPS requests implementing server side apply avoid writing temporary bearer token kubeconfig files to disk. A shared `fieldManager` value guarantees idempotent updates across repeated convergence runs without relying on `kubectl.kubernetes.io/last-applied-configuration` annotations.

The role MUST reside in `csning1998.platform_foundation` once validated across Phase 3 convergence. Owner repositories such as `platform-observability` MUST invoke the shared collection role instead of maintaining duplicate registration logic inside individual layers.

### Item D. Rejection of Terraform Ownership

Declaring `ClusterStaticEntry` objects with `kubernetes_manifest` in Terraform was evaluated and rejected for three reasons.

- Executor fragmentation breaks single play convergence and forces Terraform and Ansible to coordinate state transitions for one host identity workflow.
- Importing the Kubernetes provider into virtual machine layers such as `platform-observability-minio` couples non Kubernetes runtime modules to Kubernetes API credentials and cluster lifecycle state.
- Running Ansible outside Terraform during incident recovery cannot repair missing or stale `ClusterStaticEntry` records without duplicating the manifest definition.

## Section 3. Cost and Operational Obligations

### Item A. State Tracking Tradeoff

Terraform state does not contain owner `ClusterStaticEntry` objects under pure Ansible ownership. Running `terraform destroy` on a virtual machine layer removes compute resources and Vault bootstrap artifacts. Existing `ClusterStaticEntry` records remain on the Child cluster until an explicit Ansible decommissioning task deletes them.

### Item B. Required Mitigations

1. Each owner repository MUST execute an explicit Ansible decommissioning task to delete retired `ClusterStaticEntry` objects when a cluster is permanently removed.
2. Contract tests in Ansible MUST verify that both node alias and workload entries declare `spec.className`, `admin: false`, `downstream: false`, and empty `dnsNames`.
3. Terraform layers MUST continue exporting `registry/platform/spire-child/endpoints` values, including `controller_manager_class_name`, to Ansible without declaring `ClusterStaticEntry` resources directly.
4. Direct Kubernetes API calls MUST disable secret logging and MUST avoid writing JWT-SVID bearer tokens to persistent or temporary files on disk.
