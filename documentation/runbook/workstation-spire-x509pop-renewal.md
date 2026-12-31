# Workstation SPIRE x509pop Renewal and Recovery Runbook

This runbook defines the scheduled renewal procedure, expiry recovery procedure, and compromise revocation procedure for the operator workstation SPIRE Parent agent and SPIRE Child agent running with the `x509pop` node attestor.

## Section 1. Scope and Certificate Parameters

### Item A. Agent Inventory

- Workstation SPIRE Parent agent
    - Service unit: `spire-agent-parent.service`
    - Configuration directory: `/etc/spire/agent-parent/`
    - Issuer mount on Bastion Vault: `pki-leaf-spire-workstation`
    - Issuer role: `platform-foundation-workstation`
    - Subject CN: `platform-foundation-workstation.<stage_domain>`
    - Node alias selector: `x509pop:subject:cn:platform-foundation-workstation.<stage_domain>`
    - Default TTL: `30d` (maximum TTL: `90d`)
- Workstation SPIRE Child agent
    - Service unit: `spire-agent-child.service`
    - Configuration directory: `/etc/spire/agent-child/`
    - Issuer mount on Downstream Vault: `pki-spire-node`
    - Issuer role: `platform-foundation`
    - Subject CN: `platform-foundation-workstation.<stage_domain>`
    - Node alias selector: `x509pop:subject:cn:platform-foundation-workstation.<stage_domain>`
    - Default TTL: `30d` (maximum TTL: `90d`)

### Item B. Security Invariants

1. Every node private key MUST reside under the agent configuration directory with owner `root:root`, mode `0600`, and the SELinux label of the parent directory (`restorecon` after placement).
2. Every workload entry for a workstation operator MUST reference the `-node` alias as `parentID` rather than a certificate fingerprint agent ID (`/spire/agent/x509pop/<sha1>`).
3. An operator MUST NOT invoke `spire-server agent evict` against a banned compromised agent ID before the compromised leaf certificate expires, because eviction deletes the ban record and permits re-attestation with the same certificate.

## Section 2. Scheduled Online Renewal

### Item A. Renewal Cadence

Renew each workstation node certificate during an online window at least 10 days before expiration (every 20 days for the default 30 day TTL).

### Item B. Renewal Procedure for the Child Agent

1. Obtain a Downstream Vault token using the `vault-downstream-frontend` operator identity, which holds write access to `pki-spire-node/issue/platform-foundation`.
2. Issue a replacement leaf certificate and private key into a temporary mode `0700` directory with CN `platform-foundation-workstation.<stage_domain>` and TTL `720h`.
3. Verify the certificate chain and subject CN with `openssl x509 -noout -subject -dates`.
4. Atomically install the certificate bundle and private key into `/etc/spire/agent-child/` with mode `0600` on the key, then clear the agent data directory only after stopping `spire-agent-child.service`.
5. Start `spire-agent-child.service` and confirm that `spire-server agent list` reports the new SHA-1 agent ID with `attestation_type: "x509pop"`, `can_reattest: true`, and `banned: false`.
6. Verify that the `-node` alias entry remains intact and that every Child-bound `spire-fetch-*` wrapper returns a JWT-SVID with `iss` pointing at the SPIRE Child OIDC endpoint (while the pre-Child `vault-downstream` and `spire-child` wrappers continue returning the SPIRE Parent OIDC endpoint).

```bash
systemctl is-active spire-agent-child.service
# Pre-Child vault-downstream and spire-child wrappers report the Parent OIDC issuer.
for w in /usr/local/bin/spire-fetch-*; do
  echo "$w: $("$w" | jq -r '.jwt | split(".")[1]' | tr '_-' '/+' | awk '{l=length($0)%4; if(l==2) print $0"=="; else if(l==3) print $0"="; else print $0}' | base64 -d | jq -r '.iss')"
done
```

### Item C. Renewal Procedure for the Parent Agent

1. Issue a replacement leaf certificate and private key from Bastion Vault `pki-leaf-spire-workstation/issue/platform-foundation-workstation` with CN `platform-foundation-workstation.<stage_domain>` and TTL `720h`.
2. Atomically replace the certificate and key under `/etc/spire/agent-parent/` with mode `0600` on the key, remove stale agent state under the data directory while `spire-agent-parent.service` is stopped, and start `spire-agent-parent.service`.
3. Confirm that the Parent server lists the new fingerprint ID as `x509pop` with `can_reattest: true` and that the `-node` alias entry keeps `uid:387` and `uid:388` authorized without re-registration.

## Section 3. Expiry Recovery

When the workstation remains offline past the 30 day node certificate lifetime, `spire-agent-parent.service` or `spire-agent-child.service` fails node attestation after boot.

1. Recover the Parent agent first using Bastion Vault (`Section 2 Item C`), since Bastion Vault does not depend on Downstream Vault or the Parent agent.
2. Confirm that `spire-fetch-platform-foundation-terraform-operator-vault-downstream-frontend` returns a valid JWT-SVID.
3. Recover the Child agent using Downstream Vault (`Section 2 Item B`).
4. Remove the expired old agent record with `spire-server agent evict -spiffeID <old_agent_id>` only after the old certificate has passed its `notAfter` timestamp.

## Section 4. Compromise Revocation

Verified on SPIRE Server `1.15.3` with `x509pop` in `externalPKI` mode:

1. Run `spire-server agent ban -spiffeID <compromised_agent_id>` on the affected server.
2. Confirm `banned: true` with `spire-server agent show -spiffeID <compromised_agent_id>`.
3. A running or restarting agent holding the cached SVID receives `PermissionDenied` on `PostStatus` and `SyncAuthorizedEntries`, removes its SVID, and shuts down.
4. A clean re-attestation attempt with the banned certificate fails with `failed to attest: agent is banned`.
5. Issue a fresh leaf certificate with the same subject CN and a new private key (`Section 2`), restart the agent cleanly, and confirm the new SHA-1 agent ID attests with `banned: false` while the `-node` alias preserves all workload entries.
6. Leave the banned record in place until after the compromised certificate expires, then optionally remove it with `spire-server agent evict`.
