# ansible-linux — local execution (inside the node)

Local-execution variant of the install playbooks: runs **inside the Vault node itself**
(`connection: local`) instead of orchestrating over SSH through a bastion. Useful when you are
already on the box (or on the real on-premise VMware RHEL host) and want to install SELinux + Vault
without a control machine.

It is a thin wrapper: the playbooks here **reuse the connection-agnostic roles and artifacts** from
[`../ansible-external/`](../ansible-external/README.md) — only the execution model (local vs SSH)
differs.

## Structure

```
ansible-linux/
├── ansible.cfg            # roles_path → ../ansible-external/roles; no ProxyJump
├── inventory.yml          # single target: localhost (ansible_connection: local)
├── group_vars/all.yml     # paths + version + which config this node uses
└── playbooks/
    ├── 01-selinux.yml     # hosts: localhost, connection: local — vault_selinux role
    └── 02-vault.yml       # hosts: localhost, connection: local — vault_install role
```

Reused from the repo (must be present on the machine):
- `../ansible-external/roles/vault_selinux`, `../ansible-external/roles/vault_install`
- `../ansible-external/files/` — the SELinux RPMs and `vault-enterprise.rpm`
- `../selinux-config/policies/`, `../secrets/`, `../config/environments/`

## Differences from `ansible-external/`

| | `ansible-external/` (remote, via bastion) | `ansible-linux/` (local, inside the node) |
|---|---|---|
| Runs from | a control machine, over SSH | the node itself |
| Target | remote nodes via bastion ProxyJump | the machine running the playbook |
| Inventory | per-env, bastion + node IPs | single `localhost` |
| Node selection | `vault_config_file` per host in inventory | `vault_config_file` in `group_vars/all.yml` |
| Roles/artifacts | own | reused from `../ansible-external/` |

## Prerequisites

- RHEL 9, run directly on the target machine
- The repository present on the machine (this folder relies on sibling dirs)
- `ansible` installed locally (`pip install ansible`)
- Artifacts in `../ansible-external/files/` (see
  [`../ansible-external/README.md`](../ansible-external/README.md) for collecting them):
  - `selinux-packages/selinux-pkgs/*.rpm`
  - `vault-enterprise.rpm`
- `../secrets/` populated (`ca.pub`, `vault-public.pub`, `vault-private.key`, `vault.hclic`)
- Set `vault_config_file` in `group_vars/all.yml` to this machine's config
  (e.g. `prod/config-voter-1.hcl`)

## Usage

From inside `ansible-linux/`:

```bash
# 1. SELinux policies
ansible-playbook -i inventory.yml playbooks/01-selinux.yml --ask-become-pass

# 2. Install Vault Enterprise
ansible-playbook -i inventory.yml playbooks/02-vault.yml --ask-become-pass
```

Drop `--ask-become-pass` if you run as root. The `vault` service comes up `activating`
(waiting for unseal) — that is expected; init/unseal are manual steps (see `../DR.md`).
