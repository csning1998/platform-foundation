# Collection csning1998.platform_foundation

This collection contains every Ansible role of `platform-foundation`. The roles build the platform images through Packer and configure the platform services after Terraform creates the guests.

## Section 1. Role Families

| Prefix        | Stage                                                      |
| :------------ | :--------------------------------------------------------- |
| `base_`       | Installs packages into a Packer image                      |
| `foundation_` | Applies the common layer and the final cleanup of an image |
| `platform_`   | Configures a service on a running guest                    |
| `provision_`  | Configures a service after the platform stage completes    |
| `utils_`      | Serves other roles through `include_role`                  |
| `hypervisor_` | Configures the physical hypervisor host                    |
| `utilities`   | Configures the interactive shell of a guest                |

## Section 2. Consumption

1. A consumer repository MUST reference a role by its fully qualified name, for example `csning1998.platform_foundation.platform_postgres`.
2. A consumer repository MUST keep a role specific to the consumer in its own `ansible/roles` directory, since the `ansible-runner` module renders both `roles_path` and `collections_path` below the Ansible root of the caller.
3. A role MUST NOT contain a confidential value in its defaults or examples. A role reads a confidential value from Vault at runtime.

## Section 3. Variables

1. A variable which one role owns uses the role name as its prefix and resides in the defaults of that role.
2. A constant which several roles share resides in the defaults of `utils_common_defaults`, and each reader declares that role as a dependency in `meta/main.yaml`.
3. The caller MUST define the variables below in its own `group_vars`, since the values depend on the caller:

| Variable                         | Meaning                                                                                       |
| :------------------------------- | :-------------------------------------------------------------------------------------------- |
| `project_code`                   | Owner code of the caller, which names the Vault Proxy identity in messages                    |
| `operator_vault_url`             | Operator Vault address, `VAULT_ADDR` of `vault-proxy-env` by default in `platform-foundation` |
| `operator_vault_ca_cert_path`    | CA file of the operator Vault listener                                                        |
| `operator_vault_client_cert`     | Client certificate for the Vault Proxy, empty for a Vault without a Proxy                     |
| `operator_vault_client_key`      | Client key for the Vault Proxy, empty for a Vault without a Proxy                             |
| `platform_postgres_cluster_name` | Patroni cluster scope and namespace identifier required by `platform_postgres`                |
| `platform_postgres_client_cidrs` | Client CIDR list or space-separated string allowed to reach Postgres and Patroni              |
| `platform_etcd_cluster_name`                      | Etcd initial cluster token suffix required by `platform_etcd`                                 |
| `platform_etcd_client_cidrs`                      | Client CIDR list or space-separated string allowed to reach the etcd client port              |
| `foundation_image_finalization_expected_hostname` | Target hostname written by `foundation_image_finalization` before cloud-init cleanup          |
| `foundation_image_finalization_public_key_file`   | Local SSH public key path installed by `foundation_image_finalization`                        |
| `foundation_image_finalization_ssh_user`          | Guest login user owning `.ssh` and `authorized_keys` in `foundation_image_finalization`       |
| `base_kubernetes_microk8s_ssh_user`               | Guest login user added to the `microk8s` group by `base_kubernetes_microk8s`                  |
| `utilities_ssh_user`                              | Guest login user whose interactive shell is configured by `utilities`                         |
