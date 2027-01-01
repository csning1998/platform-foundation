# Collection Test Layout

The `csning1998.platform_foundation` test tree follows the standard Ansible Collection three-tier layout.

- `sanity/`: static check assets and future `ansible-test sanity` ignore files (`ignore-*.txt`).
- `unit/contracts/`: offline `localhost` contract playbooks grouped by role prefix and domain (`base/`, `platform/`, `provision/`, `spire/`, `operator_identity/`, `utils/`), plus shared task fixtures under `tasks/`. CI (`test:ansible`) searches this directory recursively via `pr-exec test-ansible` while skipping `tasks/`.
- `unit/python/`: offline Python unit tests and helper scripts discovered by `pytest`.
- `integration/targets/`: live verification targets (`<target>/tasks/main.yaml`) requiring active VMs, bridges, or privilege escalation, isolated from offline CI runs.
