# secrets

Vault TLS certificates, keys and license. **Nothing here is versioned** (except this README) —
the contents are distributed manually to the nodes by the Ansible `vault_install` role.

## Expected files

| File                                     | Description                                                                                  |
| ---------------------------------------- | -------------------------------------------------------------------------------------------- |
| `ca.pub`                                 | CA certificate that signs the Vault certs (used in `tls_client_ca_file` / `leader_ca_cert_file`). |
| `vault-public.pub`                       | Vault server certificate — DNS SAN `vault.domain` (no IP SAN).                                |
| `vault-private.key`                      | Private key for the server certificate.                                                      |
| `vault.hclic`                            | Vault Enterprise license.                                                                     |
| `vault-public.pub` / `vault-private.key` | Pair also used as the client cert when joining Raft (`leader_client_*`).                      |

## Where they are consumed

- **Ansible** — `vault_secrets_dir` (`group_vars/all.yml`) points to this folder; the certs and
  license are copied to `/etc/vault.d/` on each node.
- **HCL configs** (`config/environments/`) — reference the on-node paths: `/etc/vault.d/ca.pub`,
  `/etc/vault.d/vault-public.pub`, `/etc/vault.d/vault-private.key`, `/etc/vault.d/vault.hclic`.
