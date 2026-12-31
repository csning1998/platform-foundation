# SPIRE and Vault Operational Architecture

This specification documents the runtime architecture, filesystem boundaries, credential relay mechanics, and lifecycle recovery procedures of the nested Vault and nested SPIRE deployment across the operator workstation host, the SPIRE Parent virtual machine, the SPIRE Child Talos cluster, and workload guest virtual machines. Section 1 defines the dual plane trust model and architectural invariants. Section 2 specifies the cryptographic signing hierarchy, delegation rules, and attestation lifecycle. Section 3 maps those logical contracts onto concrete binaries, systemd units, containers, sockets, accounts, and files. Section 4 defines diagnostic ordering, recovery procedures, and full reset workflows. Design rationale and settled attestation decisions reside in `documentation/architecture/platform-spire-parent-frontend.md` and `documentation/architecture-decision-record/20261024_2312-workstation-spire-agent-node-attestation.md`.

## Section 1. Trust Model and Plane Separation

### Item A. Plane Definitions

1. The architecture partitions identity and secret authority into two planes within one SPIFFE trust domain, replacing static previously distributed `secret_id` credentials with short lived SVIDs issued after runtime attestation.
2. The governance and bootstrap plane comprises the Bastion Vault and the SPIRE Parent server.
3. The Bastion Vault MUST reach operational readiness prior to any Terraform apply and SHALL NOT mount any SPIRE JWT authentication backend.
4. Operator sessions targeting the Bastion Vault MUST authenticate through the host Vault Proxy managed by `parent-group-governance` using mutual TLS client certificates.
5. The workload plane comprises the Downstream Vault and the SPIRE Child server.
6. Every platform component and external consumer deployed after SPIRE Child MUST bind both its operator identity and its workload identity to SPIRE Child.
7. Only the `vault-downstream` and `spire-child` operators MUST remain permanently registered on SPIRE Parent, since both operators precede SPIRE Child in the deployment chain.
8. Nested SPIRE chains SPIRE Parent and SPIRE Child inside one trust domain to separate authority boundaries, distinct from cross domain federation which exchanges trust bundles across separate trust domains.

### Item B. Architectural Invariants

1. Every credential required to bootstrap a plane MUST originate from a preceding plane. A plane SHALL NOT depend on a credential issued by a subordinate plane.
2. Each SPIRE server issuer MUST map to a dedicated JWT authentication mount on the Downstream Vault. Separate issuers SHALL NOT share an unsynchronized JWT public key store.

### Item C. Trust and Dependency Flow

The diagram below summarizes the directed acyclic dependency graph defined in Item A and Item B. Solid edges denote certificate signing, bootstrap ordering, or SVID issuance. Dashed edges denote runtime JWT-SVID validation against an issuer OIDC Discovery endpoint.

```mermaid
flowchart TD
    subgraph PLANE0 ["Governance and Bootstrap Plane"]
        BASTION["Bastion Vault (mTLS Proxy)"]
        PARENT["SPIRE Parent (Bare-Metal VM)"]
        P_OIDC["Parent OIDC Discovery Provider"]
    end

    subgraph PLANE1 ["Workload Plane"]
        DOWN["Downstream Vault"]
        CHILD["SPIRE Child (Talos, spire-nested)"]
        C_OIDC["Child OIDC Discovery Provider"]
    end

    subgraph CONSUMERS ["Identity Consumers"]
        HOST_OP["Workstation Operators (Parent / Child Agents)"]
        GUEST_WL["Guest Workloads (Agent / spiffe-helper / Vault Agent)"]
    end

    BASTION -->|"pki-intermediate-spire"| PARENT
    BASTION -->|"pki-intermediate-vault-downstream and pki-leaf-platform"| DOWN
    PARENT --> P_OIDC
    PARENT -->|"k8s_psat and upstreamauthority/spire"| CHILD
    CHILD --> C_OIDC
    P_OIDC -.->|"Parent JWT mount"| DOWN
    C_OIDC -.->|"Child JWT mount"| DOWN
    PARENT -->|"Pre-Child operator SVID"| HOST_OP
    CHILD -->|"Post-Child operator SVID"| HOST_OP
    CHILD -->|"Workload SVID"| GUEST_WL
    HOST_OP -->|"JWT-SVID login"| DOWN
    GUEST_WL -->|"JWT-SVID login"| DOWN
```

## Section 2. Cryptographic Hierarchy, Delegation, and Attestation

### Item A. PKI Signing Chain and Bootstrap Exceptions

| Tier   | Issuer                                      | Output and Constraints                                                                                                                   |
| ------ | ------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| Tier 1 | Bastion `pki-root`                          | Self signed P-384 Root CA declaring `prevent_destroy`                                                                                    |
| Tier 2 | Bastion `pki-intermediate-spire`            | Stage domain Name Constraints signing the SPIRE Parent Intermediate CA                                                                   |
| Tier 2 | Bastion `pki-intermediate-vault-downstream` | Platform domain and network Name Constraints excluding the Bastion publish network and SPIFFE URIs, signing the Downstream Issuing CA    |
| Tier 2 | Bastion `pki-leaf-platform`                 | Zero path length issuing leaf listener certificates for SPIRE Parent OIDC and Downstream Vault, both preceding the Downstream Issuing CA |
| Tier 2 | Bastion `pki-leaf-spire-workstation`        | Zero path length issuing `x509pop` leaf node attestation certificates (30 day default TTL, 90 day maximum TTL) for the workstation SPIRE Parent agent |
| Tier 3 | Downstream Issuing Intermediate             | Leaf TLS certificates for Keycloak, Harbor Upstream, Cilium, and workload services                                                       |
| Tier 3 | Downstream `pki-spire-node`                 | Node attestation intermediate CA issuing `x509pop` leaf certificates (30 day default TTL, 90 day maximum TTL) for SPIRE Child agents     |
| Tier 3 | SPIRE Parent Intermediate CA                | SPIRE Child Intermediate CA via `upstreamauthority/spire` and Parent tier SVIDs                                                          |
| Tier 3 | SPIRE Child Intermediate CA                 | Child tier operator and workload SVIDs                                                                                                   |

1. SPIRE Parent lacks an SVID during initial Intermediate CA signing. AppRole authentication against `pki-intermediate-spire` SHALL remain the sole permitted static credential bootstrap exception.
2. The AppRole secret ID (`VAULT_APPROLE_SECRET_ID`) MUST be written directly to a root only systemd `EnvironmentFile` and MUST NOT enter Terraform state.
3. Listener certificates for SPIRE Parent OIDC and Downstream Vault MUST be issued by `pki-leaf-platform` to satisfy Section 1 Item B requirement 1.

### Item B. Nested Server Delegation and JWT Verification Boundary

1. A single SPIRE Server instance accepts exactly one `UpstreamAuthority` plugin configuration.
2. SPIRE Parent MUST configure `upstreamauthority/vault`. SPIRE Child MUST configure `upstreamauthority/spire` and SHALL NOT declare `upstreamauthority/vault`.
3. Role `provision-spire-child` MUST populate the `k8s_psat` configuration beneath the SPIRE Parent server configuration directory to attest the colocated upstream SPIRE Agent pod inside the Talos cluster, registering the upstream agent node alias and Child server entry on SPIRE Parent.
4. X.509-SVID validation SHALL follow the certificate chain in Item A directly.
5. Since `upstreamauthority/vault` does not implement the `PublishJWTKey` RPC, JWT-SVID validation MUST follow the one issuer per mount boundary defined in Section 1 Item B requirement 2.
6. The Downstream Vault MUST mount `platform-foundation-spire-parent-jwt-svid-provider` for SPIRE Parent OIDC. The Downstream Vault MUST mount an independent `auth/jwt` backend provisioned by `provision-spire-child` for SPIRE Child OIDC.

### Item C. Node Attestation and SVID Lifecycle

1. The upstream SPIRE Agent pod of SPIRE Child MUST attest to SPIRE Parent with `k8s_psat`.
2. Both operator workstation agents attest with `x509pop` as of 2026-12-28 (Parent agent using Bastion `pki-leaf-spire-workstation` role `platform-foundation-workstation`; Child agent using Downstream `pki-spire-node` role `platform-foundation`, both with 30 day default TTL, 90 day maximum TTL, and mode `0600` private keys). Unmigrated workload guest agents retain `join_token`.
3. SPIRE Child enables `x509pop` in `externalPKI` mode, trusting the Downstream Vault `pki-spire-node` intermediate CA (default TTL 30 days, maximum TTL 90 days).
4. A `join_token` credential on unmigrated guest agents is single use and valid for initial attestation alone. Subsequent agent SVID rotations MUST authenticate with an active, unexpired agent SVID.
5. SPIRE Parent leaves `agent_ttl` unset and inherits `platform_spire_parent_default_svid_ttl` (`1h`). SPIRE Child deploys `spire-nested` `0.30.2` with default `defaultX509SvidTTL` (`4h`).
6. For unmigrated `join_token` guest agents, downtime exceeding the agent SVID TTL causes rotation failure, rejects reuse of the consumed `join_token`, and prevents creation of the Workload API socket. For `x509pop` workstation agents, downtime causes attestation failure only after the 30 day node certificate expires.
7. Using `x509pop` extends the theft window of an on disk workstation node private key from 1 hour on Parent and 4 hours on Child to the node certificate lifetime, bounded by `spire-server agent ban` and certificate expiry.
8. The workstation Parent agent MUST attest with Bastion `pki-leaf-spire-workstation` and MUST NOT adopt a Downstream Vault `x509pop` certificate, to preserve Section 1 Item B requirement 1.
9. Every workstation operator workload entry MUST reference the `-node` alias selecting `x509pop:subject:cn:<cn>` rather than a certificate fingerprint agent ID (`/spire/agent/x509pop/<sha1>`).

### Item D. Workload Attestation Mechanisms

1. Shared workstation Workload API sockets MUST enforce per operator isolation through the `unix` WorkloadAttestor using distinct `unix:uid` selectors.
2. Workload guest containers MUST attest through the `docker` WorkloadAttestor matching rootless Podman cgroup paths (`/user-<uid>.slice/`) to obtain JWT-SVIDs with audience `vault`.

## Section 3. Physical Deployment and Filesystem Boundaries

### Item A. SPIRE Parent Control Plane VM

Roles `base_baremetal_spire` and `platform_spire_parent` deploy the SPIRE Parent control plane under system user and group `spire:spire`.

- Binaries installed from checksum verified official release archives
    - `/usr/local/bin/spire-server`
    - `/usr/local/bin/oidc-discovery-provider`
- Systemd units reading `EnvironmentFile` as `root` before dropping privileges to `spire`
    - `/etc/systemd/system/spire-server.service`
    - `/etc/systemd/system/spire-oidc-discovery-provider.service`
- Server configuration directory with root only secret file `upstream-authority.env` storing `VAULT_APPROLE_SECRET_ID` and `k8s-psat/` storing Child cluster verification files
    - `/etc/spire/server/server.conf`
    - `/etc/spire/server/upstream-ca.pem`
    - `/etc/spire/server/upstream-authority.env`
    - `/etc/spire/server/k8s-psat/`
- Server data directory storing the datastore and CA keys, with the Admin API bound exclusively to the local Unix socket
    - `/opt/spire/server/data`
    - `/opt/spire/server/data/private/api.sock`
- OIDC configuration and TLS files issued by `pki-leaf-platform` and reissued when remaining validity drops below 30 days
    - `/etc/spire/oidc-discovery-provider/oidc-discovery-provider.conf`
    - `/etc/spire/oidc-discovery-provider/server.crt`
    - `/etc/spire/oidc-discovery-provider/server.key`
    - `/etc/spire/oidc-discovery-provider/ca-chain.pem`

### Item B. Operator Workstation Host

Role `utils_spire_agent` derives unit and directory suffixes from `utils_spire_agent_instance` (`parent`, `child`, or empty for the legacy single agent layout). Role `utils_terraform_operator_identity` realizes Section 2 Item D requirement 1. Command `platform terraform` resolves `terraform_operator_subject`, invokes the corresponding wrapper, and exports the JWT-SVID into `TERRAFORM_VAULT_AUTH_JWT` without writing the JWT to any plan or state. Active `tools/platform` implementations converge on `spire-fetch-<owner>` with `-spiffeID`. Existing `spire-fetch-<owner>-terraform-operator-*` scripts represent legacy per operator naming.

- Agent binary shared across all workstation instances
    - `/usr/local/bin/spire-agent`
- Systemd units declaring `RuntimeDirectory` without `RuntimeDirectoryPreserve=yes` to retain SELinux labels across restarts
    - `/etc/systemd/system/spire-agent-parent.service`
    - `/etc/systemd/system/spire-agent-child.service`
    - `/etc/systemd/system/spire-agent.service`
- Root restricted agent configuration files containing server endpoints and attestor settings
    - `/etc/spire/agent-parent/agent.conf`
    - `/etc/spire/agent-child/agent.conf`
    - `/etc/spire/agent/agent.conf`
- Root restricted agent data directories storing node keys and cached agent SVIDs
    - `/opt/spire/agent/data-parent`
    - `/opt/spire/agent/data-child`
    - `/opt/spire/agent/data`
- Workload API sockets created only after node attestation succeeds per Section 2 Item C requirement 6
    - `/run/spire-agent-parent/public/api.sock`
    - `/run/spire-agent-child/public/api.sock`
    - `/run/spire-agent/public/api.sock`
- Wrapper scripts using mode `0755` owned by `root:root` to target the instance socket with audience `vault`
    - `/usr/local/bin/spire-fetch-<name>`
    - `/usr/local/bin/spire-fetch-<name>-<instance>`
- Sudoers drop in files using mode `0440` owned by `root:root` to authorize `sudo -u svc-<name>` invocation alone
    - `/etc/sudoers.d/terraform-operator-identity-<name>`
- Service accounts using `/usr/sbin/nologin` with no home directory to satisfy `unix:uid` isolation
    - `svc-<name>` (system user and group)
- Related host artifacts managed by Downstream PKI trust import and `platform hosts sync`
    - `/etc/pki/ca-trust/source/anchors/platform-foundation-trust-bundle.crt`
    - `/etc/hosts` entries matching `*.homelab-infra.dev`

### Item C. Workload Guest VM and Vault Agent Relay

Role `utils_vault_agent` implements a three stage relay on workload guest VMs, excluding static Vault tokens from guest hosts:

1. Unit `spire-agent.service` attests the guest and exposes `/run/spire-agent/public/api.sock`.
2. Container `spiffe-helper` (`spiffe-helper:0.11.0`, `daemon_mode = true`) satisfies Section 2 Item D requirement 2, writes JWT-SVIDs to `/run/spiffe-helper/vault.jwt`, and serves health checks on port `8090`.
3. Unit `vault-agent.service` consumes `/run/spiffe-helper/vault.jwt`, writes the renewed Vault token into an isolated sink directory, executes `/etc/vault.d/deploy-certs.sh` to append the Downstream Issuing Intermediate certificate chain to the leaf certificate, deploys certificate files atomically, and triggers the caller reload command.
4. Container `spiffe-helper` MUST bind mount the parent directory of `utils_vault_agent_socket_dir` (default `/run/spire-agent`). Container `spiffe-helper` MUST NOT bind mount `/run/spire-agent/public` directly, because `spire-agent.service` recreates `RuntimeDirectory` with a new inode on every restart.

- Vault binary and systemd unit depending on `network-online.target` and `docker.service`
    - `/usr/local/bin/vault`
    - `/etc/systemd/system/vault-agent.service`
- Vault Agent and `spiffe-helper` configuration files owned by `vault:vault`
    - `/etc/vault.d/vault-agent.hcl`
    - `/etc/vault.d/spiffe-helper.conf`
    - `/etc/vault.d/vault-ca.crt`
    - `/etc/vault.d/deploy-certs.sh`
- Mode `0600` token sink file isolated from `vault:vault` configuration files
    - `/etc/vault.d/token/vault-token`
- Rendered certificate files storing the leaf certificate with the intermediate chain and a mode `0600` private key
    - `/etc/vault.d/certs/server.crt`
    - `/etc/vault.d/certs/server.key`
    - `/etc/vault.d/certs/ca.crt`
- Helper container, JWT output file, and PID state bind mounting parent socket directory `/run/spire-agent`
    - Container `spiffe-helper` (`spiffe-helper:0.11.0`)
    - `/run/spiffe-helper/vault.jwt`
    - `/var/run/vault-agent.pid`

## Section 4. Diagnostics, Recovery, and Reset Procedures

Procedures in this section are ordered from least destructive to most destructive.

### Item A. Diagnostic Sequence

1. For workstation authentication failures, inspect `spire-agent-<instance>.service` state first, then inspect journal logs for `x509pop` certificate expiry, `failed to attest: agent is banned`, or `PermissionDenied` (`join token was not provided` applies only to unmigrated `join_token` guest agents), and finally verify presence of `/run/spire-agent-<instance>/public/api.sock`.
2. For guest certificate renewal failures, inspect `spire-agent.service` state first, then inspect `spiffe-helper` container logs and the modification timestamp of `/run/spiffe-helper/vault.jwt`, and finally inspect `vault-agent.service` and `/etc/vault.d/token/vault-token`.

### Item B. Workstation `x509pop` Renewal and Expiry Recovery

1. Renew or recover workstation `x509pop` agents by following `documentation/runbook/workstation-spire-x509pop-renewal.md`, recovering the Parent agent from Bastion `pki-leaf-spire-workstation` before the Child agent from Downstream `pki-spire-node` to match the Section 1 Item C dependency order.
2. Confirm that `-node` alias entries remain intact; new leaf certificates sharing the same subject CN attest under a new SHA-1 agent ID without re-registering workload entries. Do not invoke `spire-server agent evict` against a banned compromised agent ID before the compromised leaf certificate expires.
3. For legacy unmigrated guest agents still attesting with `join_token`, replace the owning layer `local_file.inventory` resource to regenerate a token and register workload entries referencing the new agent SPIFFE ID again.

### Item C. SPIRE Server Trust Domain Reinitialization

1. To reinitialize the SPIRE Parent trust domain and datastore without destroying the VM, set `platform_spire_parent_trust_domain_reinitialization = true` for one Ansible run.
2. Task block `A4` in `roles/platform_spire_parent/tasks/A-data-disk.yaml` stops `spire-server`, deletes datastore and CA key material beneath `/opt/spire/server/data`, and restarts `spire-server`.
3. Immediately reset `platform_spire_parent_trust_domain_reinitialization` to `false` after the run and attest all downstream SPIRE agents again.

### Item D. Workstation Host Full Reset

Directories `/etc/sudoers.d/`, `/etc/spire/`, and `/opt/spire/` restrict traversal to `root`. Unprivileged shells such as `zsh` fail to expand glob patterns inside mode `0750` directories. Every sudoers drop in path MUST be listed and deleted explicitly.

1. Enumerate restricted entries and service accounts:

    ```bash
    sudo ls -la /etc/sudoers.d/ /etc/spire/ /opt/spire/
    getent passwd | grep '^svc-'
    ```

2. Disable units, delete unit files, clear cached `not-found failed` state, and remove SPIRE directories, binaries, and wrappers:

    ```bash
    sudo systemctl disable --now spire-agent.service spire-agent-child.service spire-agent-parent.service
    sudo rm -f \
      /etc/systemd/system/spire-agent.service \
      /etc/systemd/system/spire-agent-child.service \
      /etc/systemd/system/spire-agent-parent.service
    sudo systemctl daemon-reload
    sudo systemctl reset-failed spire-agent.service spire-agent-child.service spire-agent-parent.service
    sudo rm -rf /etc/spire /opt/spire /run/spire-agent /run/spire-agent-child /run/spire-agent-parent
    sudo rm -f /usr/local/bin/spire-agent /usr/local/bin/spire-fetch-*
    ```

3. Delete every enumerated sudoers drop in by explicit filename and remove each `svc-*` account:

    ```bash
    sudo rm -f /etc/sudoers.d/terraform-operator-identity-<exact-name>
    sudo userdel "svc-<exact-name>"
    ```

4. When resetting Downstream PKI concurrently, remove the trust anchor and refresh the host trust store:

    ```bash
    sudo rm -f /etc/pki/ca-trust/source/anchors/platform-foundation-trust-bundle.crt
    sudo update-ca-trust
    ```

5. Verify zero loaded units, zero unit files, zero running processes, zero `svc-*` accounts, and zero `terraform-operator-identity-*` drop ins:

    ```bash
    systemctl list-units --all '*spire*' --no-pager
    systemctl list-unit-files '*spire*' --no-pager
    pgrep -af spire | grep -v 'pgrep -af spire' || echo "clean"
    getent passwd | grep '^svc-' || echo "clean"
    sudo ls -la /etc/sudoers.d/
    ```

6. Subsequent greenfield applies of `provision-spire-parent` and `provision-spire-child` recreate the host units, wrappers, sudoers drop ins, and `svc-*` accounts.

### Item E. Guest VM In Place Reset

Execute this procedure when resetting SPIRE Agent and Vault Agent on a retained guest VM:

```bash
sudo systemctl disable --now vault-agent.service
sudo docker rm -f spiffe-helper
sudo systemctl disable --now spire-agent.service
sudo rm -f /etc/systemd/system/vault-agent.service /var/run/vault-agent.pid /etc/systemd/system/spire-agent.service
sudo rm -rf /run/spiffe-helper /etc/vault.d/token /etc/vault.d/certs /etc/spire/agent /opt/spire/agent/data /run/spire-agent
sudo rm -f /etc/vault.d/spiffe-helper.conf /etc/vault.d/vault-agent.hcl /etc/vault.d/vault-ca.crt /etc/vault.d/deploy-certs.sh
sudo systemctl daemon-reload
sudo systemctl reset-failed vault-agent.service spire-agent.service
```

Apply the owning Terraform layer or Ansible playbook again afterward to reissue the join token, restart `spire-agent`, recreate `spiffe-helper`, and regenerate `/etc/vault.d/certs/*`.
