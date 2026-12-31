# Hypervisor and Platform VM Reboot Verification Runbook

This runbook defines the verification commands for executing a full platform virtual machine reboot and validating zero touch recovery across `platform-foundation` and `platform-observability`.

## Section 1. Preconditions and Reboot Mechanics

### Item A. Guest Agent Limitation

None of the ten platform virtual machines currently run `qemu-guest-agent`. Invoking `virsh -c qemu:///system reboot <vm>` sends an ACPI signal that the guest operating systems ignore, leaving every `boot_id` unchanged.

- Linux virtual machines accessed over SSH MUST be rebooted with `sudo systemctl reboot`.
- Talos virtual machines MUST be rebooted with `talosctl reboot` using an ephemeral mode `0600` `talosconfig` file removed on shell exit.
- `platform-foundation-vault-downstream-frontend-node-00` MAY fall back to `virsh -c qemu:///system reset` when the Bastion Vault `talosconfig` is not reachable from the active shell environment.
- Every reboot verification run MUST compare `boot_id` values or Talos `/proc/uptime` before and after signaling to confirm that each guest genuinely restarted.

### Item B. Virtual Machine Inventory

- SSH accessible Linux virtual machines
    - `platform-foundation-spire-parent-node-00`
    - `platform-foundation-haproxy-frontend-node-00`
    - `platform-foundation-harbor-upstream-frontend-node-00`
    - `platform-observability-haproxy-node-00`
    - `platform-observability-minio-node-00`
    - `platform-observability-frontend-node-00`
- Talos virtual machines
    - `platform-foundation-vault-downstream-frontend-node-00` (`172.16.127.200`)
    - `platform-foundation-spire-child-node-00` (`172.16.126.200`)
    - `platform-foundation-cilium-hubble-node-00` (`172.16.129.10`)
    - `platform-foundation-keycloak-frontend-node-00` (`172.16.130.200`)
- Protected resources that MUST remain untouched
    - `win_vm` (`shut off`)
    - All running host Podman containers including `parent-group-governance-vault-bastion`

## Section 2. Pre Reboot Baseline Capture

### Item A. Telemetry and `boot_id` Baseline

Run the following command block inside `bash` before signaling any reboot. Plain HTTP returns an empty reply (`HTTP=000`), because the `vault-telemetry` listener accepts HTTPS only.

```bash
set -u
VMS=(
  platform-foundation-spire-parent-node-00
  platform-foundation-haproxy-frontend-node-00
  platform-foundation-vault-downstream-frontend-node-00
  platform-foundation-spire-child-node-00
  platform-foundation-harbor-upstream-frontend-node-00
  platform-foundation-cilium-hubble-node-00
  platform-foundation-keycloak-frontend-node-00
  platform-observability-haproxy-node-00
  platform-observability-minio-node-00
  platform-observability-frontend-node-00
)

echo "=== 0. PRE-REBOOT TELEMETRY CHECK ==="
curl -sS -k --connect-timeout 3 -o /dev/null \
  -w "vault-telemetry 172.16.249.1:8202 -> HTTP=%{http_code} SSL=%{ssl_verify_result}\n" \
  https://172.16.249.1:8202/v1/sys/metrics 2>&1 || true

echo "=== 1. RECORD PRE-REBOOT BOOT_IDS (where SSH accessible) ==="
for vm in "${VMS[@]}"; do
  bid="$(ssh -o BatchMode=yes -o ConnectTimeout=3 "$vm" 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null || echo 'talos-or-no-ssh')"
  printf "BEFORE %-56s %s\n" "$vm" "$bid"
done
```

## Section 3. Reboot Trigger and Endpoint Recovery Polling

### Item A. Graceful Reboot Trigger

Signal the six SSH Linux guests with `sudo systemctl reboot` and the Talos guests with `talosctl reboot` (falling back to `virsh -c qemu:///system reset` only for `vault-downstream` when Bastion `talosconfig` is unavailable). Do not rely on `virsh reboot` alone.

```bash
set -u
SSH_VMS=(
  platform-foundation-spire-parent-node-00
  platform-foundation-haproxy-frontend-node-00
  platform-foundation-harbor-upstream-frontend-node-00
  platform-observability-haproxy-node-00
  platform-observability-minio-node-00
  platform-observability-frontend-node-00
)

REBOOT_START="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "REBOOT_START=$REBOOT_START"
for vm in "${SSH_VMS[@]}"; do
  ssh -o BatchMode=yes -o ConnectTimeout=4 "$vm" 'sudo systemctl reboot' >/dev/null 2>&1 &
done
# For each Talos cluster with a prepared ephemeral mode 0600 talosconfig:
#   talosctl --talosconfig "$TC_PATH" reboot >/dev/null 2>&1 &
# For vault-downstream if Bastion talosconfig is unreachable:
#   virsh -c qemu:///system reset platform-foundation-vault-downstream-frontend-node-00
wait
```

### Item B. Strict TLS Recovery Poll

Wait for shutdown and boot transition, then poll the eleven verified strict TLS endpoints with zero manual restarts until all return the expected status and `SSL=0`.

```bash
set -u
sleep 35

check_one() {
  local host="$1" port="$2" ip="$3" url="$4" want="$5"
  local out
  out="$(curl -sS --connect-timeout 3 --max-time 6 --resolve "${host}:${port}:${ip}" -o /dev/null -w "%{http_code}:%{ssl_verify_result}" "$url" 2>/dev/null || echo "000:1")"
  [ "$out" = "$want" ]
}

DEADLINE=$(( $(date +%s) + 600 ))
while true; do
  PENDING=()
  check_one "vault-downstream.production.homelab-infra.dev" 443 172.16.127.250 "https://vault-downstream.production.homelab-infra.dev:443/v1/sys/health" "200:0" || PENDING+=("vault")
  check_one "172.16.125.200" 8443 172.16.125.200 "https://172.16.125.200:8443/keys" "200:0" || PENDING+=("spire-parent")
  check_one "172.16.126.251" 443 172.16.126.251 "https://172.16.126.251/keys" "200:0" || PENDING+=("spire-child")
  check_one "harbor-upstream.production.homelab-infra.dev" 443 172.16.128.250 "https://harbor-upstream.production.homelab-infra.dev/api/v2.0/health" "200:0" || PENDING+=("harbor")
  check_one "keycloak.production.homelab-infra.dev" 443 172.16.130.250 "https://keycloak.production.homelab-infra.dev/realms/master/.well-known/openid-configuration" "200:0" || PENDING+=("keycloak")
  check_one "platform-foundation-haproxy-frontend.production.homelab-infra.dev" 8404 172.16.131.200 "https://platform-foundation-haproxy-frontend.production.homelab-infra.dev:8404/" "401:0" || PENDING+=("pf-haproxy")
  check_one "stats.observability.production.homelab-infra.dev" 8404 172.16.157.200 "https://stats.observability.production.homelab-infra.dev:8404/" "401:0" || PENDING+=("pobs-haproxy")
  check_one "platform-observability-minio.production.homelab-infra.dev" 9000 172.16.156.250 "https://platform-observability-minio.production.homelab-infra.dev:9000/minio/health/ready" "200:0" || PENDING+=("minio")
  check_one "grafana.observability.production.homelab-infra.dev" 443 172.16.155.250 "https://grafana.observability.production.homelab-infra.dev/api/health" "200:0" || PENDING+=("grafana")
  check_one "mimir.observability.production.homelab-infra.dev" 443 172.16.155.250 "https://mimir.observability.production.homelab-infra.dev/ready" "400:0" || PENDING+=("mimir")
  check_one "loki.observability.production.homelab-infra.dev" 443 172.16.155.250 "https://loki.observability.production.homelab-infra.dev/ready" "400:0" || PENDING+=("loki")

  NOW="$(date -u +%H:%M:%SZ)"
  if [ "${#PENDING[@]}" -eq 0 ]; then
    echo "[$NOW] ALL 11 STRICT-TLS ENDPOINTS RECOVERED ZERO-TOUCH!"
    break
  fi
  echo "[$NOW] pending(${#PENDING[@]}): ${PENDING[*]}"
  if [ "$(date +%s)" -ge "$DEADLINE" ]; then
    echo "TIMEOUT reached with pending: ${PENDING[*]}"
    break
  fi
  sleep 15
done
```

## Section 4. Post Reboot Verification Suite

### Item A. `boot_id`, HAProxy Persistence, and Workstation SPIRE Checks

Run the checks below after recovery polling completes to verify actual restarts, `sysctl` persistence, `keepalived`, `haproxy`, and JWT-SVID claim issuance without printing raw tokens.

```bash
set -u
VMS=(
  platform-foundation-spire-parent-node-00
  platform-foundation-haproxy-frontend-node-00
  platform-foundation-vault-downstream-frontend-node-00
  platform-foundation-spire-child-node-00
  platform-foundation-harbor-upstream-frontend-node-00
  platform-foundation-cilium-hubble-node-00
  platform-foundation-keycloak-frontend-node-00
  platform-observability-haproxy-node-00
  platform-observability-minio-node-00
  platform-observability-frontend-node-00
)

echo "=== 5. POST-REBOOT BOOT_IDS ==="
for vm in "${VMS[@]}"; do
  bid="$(ssh -o BatchMode=yes -o ConnectTimeout=4 "$vm" 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null || echo 'talos-or-no-ssh')"
  printf "AFTER  %-56s %s\n" "$vm" "$bid"
done

echo "=== 6. HAPROXY NONLOCAL_BIND / KEEPALIVED / HAPROXY ==="
for h in platform-foundation-haproxy-frontend-node-00 platform-observability-haproxy-node-00; do
  echo "--- $h ---"
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$h" \
    'echo -n "nonlocal_bind="; sysctl -n net.ipv4.ip_nonlocal_bind; echo -n "keepalived="; systemctl is-active keepalived; echo -n "haproxy="; systemctl is-active haproxy' 2>&1 || true
done

echo "=== 7. SPIRE HOST WRAPPERS & AGENTS ==="
systemctl is-active spire-agent-parent spire-agent-child || true
for w in spire-fetch-platform-foundation-terraform-operator-spire-child spire-fetch-platform-observability; do
  echo -n "$w: "
  "/usr/local/bin/$w" | jq -r .jwt | cut -d'.' -f2 | tr '_-' '/+' \
    | awk '{l=length%4; if(l) for(i=0;i<4-l;i++) $0=$0"="; print}' \
    | base64 -d | jq -c '{iss, sub, aud}' 2>&1 || true
done
```

### Item B. MAC Uniqueness, Protected Resources, Final TLS Snapshot, and Time Sync

Run the remaining checks to confirm zero MAC collisions, intact protected workloads, strict TLS status across all endpoints, and `chronyc tracking` convergence.

```bash
set -u
echo "=== 8. MAC UNIQUENESS & PROTECTED RESOURCES ==="
virsh -c qemu:///system list --all
DUPES="$(for vm in $(virsh -c qemu:///system list --all --name | grep -v '^$'); do
  virsh -c qemu:///system domiflist "$vm" 2>/dev/null | awk 'NR>2 && $5!="" {print $5}'
done | sort | uniq -d)"
if [ -z "$DUPES" ]; then echo "MAC_CHECK=ZERO_COLLISIONS"; else echo "MAC_CHECK=COLLISIONS:$DUPES"; fi
podman ps --format '{{.Names}} {{.Status}}' | sort

echo "=== 9. FINAL STRICT TLS SNAPSHOT ==="
check() {
  local name="$1" url="$2" host="$3" ip="$4" port="$5"
  local res
  res="$(curl -sS --connect-timeout 4 --max-time 8 --resolve "${host}:${port}:${ip}" -o /dev/null -w "HTTP=%{http_code} SSL=%{ssl_verify_result}" "$url" 2>&1 || true)"
  printf "%-28s %s\n" "$name" "$res"
}
check "vault-downstream"   "https://vault-downstream.production.homelab-infra.dev:443/v1/sys/health" "vault-downstream.production.homelab-infra.dev" "172.16.127.250" "443"
check "spire-parent-oidc"  "https://172.16.125.200:8443/keys" "172.16.125.200" "172.16.125.200" "8443"
check "spire-child-oidc"   "https://172.16.126.251/keys" "172.16.126.251" "172.16.126.251" "443"
check "harbor-upstream"    "https://harbor-upstream.production.homelab-infra.dev/api/v2.0/health" "harbor-upstream.production.homelab-infra.dev" "172.16.128.250" "443"
check "keycloak"           "https://keycloak.production.homelab-infra.dev/realms/master/.well-known/openid-configuration" "keycloak.production.homelab-infra.dev" "172.16.130.250" "443"
check "pf-haproxy-stats"   "https://platform-foundation-haproxy-frontend.production.homelab-infra.dev:8404/" "platform-foundation-haproxy-frontend.production.homelab-infra.dev" "172.16.131.200" "8404"
check "pobs-haproxy-stats" "https://stats.observability.production.homelab-infra.dev:8404/" "stats.observability.production.homelab-infra.dev" "172.16.157.200" "8404"
check "pobs-minio"         "https://platform-observability-minio.production.homelab-infra.dev:9000/minio/health/ready" "platform-observability-minio.production.homelab-infra.dev" "172.16.156.250" "9000"
check "pobs-grafana"       "https://grafana.observability.production.homelab-infra.dev/api/health" "grafana.observability.production.homelab-infra.dev" "172.16.155.250" "443"
check "pobs-mimir"         "https://mimir.observability.production.homelab-infra.dev/ready" "mimir.observability.production.homelab-infra.dev" "172.16.155.250" "443"
check "pobs-loki"          "https://loki.observability.production.homelab-infra.dev/ready" "loki.observability.production.homelab-infra.dev" "172.16.155.250" "443"
check "cilium-hubble"      "https://hubble.platform-foundation-cilium-hubble.production.homelab-infra.dev/" "hubble.platform-foundation-cilium-hubble.production.homelab-infra.dev" "172.16.129.251" "443"

echo "=== 10. CHRONO / UTC CHECK ==="
for vm in platform-foundation-spire-parent-node-00 platform-observability-minio-node-00 platform-observability-frontend-node-00; do
  echo "--- $vm ---"
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$vm" \
    'date -u; timedatectl status 2>/dev/null | grep -E "Time zone|synchronized|NTP" || true; chronyc tracking 2>/dev/null | grep -E "System time|Root dispersion|Leap" || true' 2>&1 || true
done
```

### Item C. Host `tmpfiles` ACL Check

Run the host `tmpfiles` check separately inside `bash <<'SCRIPT' ... SCRIPT` to avoid changing interactive `zsh` shell options.

```bash
bash <<'SCRIPT'
set -euo pipefail
sudo systemd-tmpfiles --create /etc/tmpfiles.d/z-node-exporter-acl.conf
ls -la /etc/tmpfiles.d/z-node-exporter-acl.conf
SCRIPT
```

## Section 5. Known Verification Exceptions

- `vault-telemetry` on `https://172.16.249.1:8202/v1/sys/metrics` returns `HTTP=200` with `SSL=20` against the workstation default trust store because the Bastion telemetry terminator presents a separate trust chain or hostname.
- `platform-observability-minio-node-00` and `platform-observability-frontend-node-00` report OS time zone `Asia/Taipei`, and their SPIRE agent units enforce `TZ=UTC` explicitly.
