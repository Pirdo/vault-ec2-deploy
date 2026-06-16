# ansible-external — Vault Enterprise on RHEL 9 (remote / via bastion)

Playbooks to install Vault Enterprise on RHEL 9 virtual-machine clusters (nonprod, production, DR)
**from outside**, over SSH through the bastion (control machine → bastion → private nodes).

> For running the **same install locally, on the node itself** (no SSH), use
> [`ansible-linux/`](../ansible-linux/README.md) instead — it reuses the roles from here.

The nodes **have no internet access** — all artifacts must be collected from the bastion before running.

---

## Structure

```
ansible-external/
├── ansible.cfg                   # ProxyJump via bastion, host_key_checking off
├── group_vars/all.yml            # Global variables (paths, versions, ProxyJump)
├── inventory/
│   ├── nonprod.yml               # 3 voters (10.2.x.x)
│   ├── production.yml            # 6 nodes: 3 voters + 3 non-voters (10.0.x.x)
│   └── dr.yml                    # 3 DR nodes (10.1.x.x)
├── playbooks/
│   ├── 01-selinux.yml            # Installs the SELinux policies (run first)
│   └── 02-vault.yml              # Installs and configures Vault Enterprise
├── roles/
│   ├── vault_selinux/
│   │   └── tasks/main.yml
│   └── vault_install/
│       ├── tasks/main.yml
│       └── files/
│           ├── vault.service        # systemd unit file (static)
│           └── vault.env            # VAULT_ADDR and VAULT_SKIP_VERIFY
└── files/
    ├── selinux-packages/            # SELinux package .rpm files (copy from the bastion)
    └── vault-enterprise.rpm         # Vault Enterprise RPM (copy from the bastion)
```

> The SELinux policy itself lives in `selinux-config/policies/` (referenced by
> `vault_selinux_source_dir` in `group_vars/all.yml`).

---

## Prerequisites (done once per environment)

### 1. Collect the SELinux packages on the bastion

```bash
# On the bastion (via SSH):
sudo yumdownloader --downloadonly --downloaddir=/tmp/selinux-pkgs \
  policycoreutils-devel setools-console rpm-build \
  selinux-policy-devel selinux-policy-targeted \
  make checkpolicy

# Back on the MacBook:
scp -r ec2-user@<BASTION_IP>:/tmp/selinux-pkgs/ ansible-external/files/selinux-packages/
```

### 2. Collect the Vault Enterprise RPM

```bash
# Back on the MacBook (the RPM should already be on the bastion from a previous install):
scp ec2-user@<BASTION_IP>:/tmp/vault-enterprise.rpm ansible-external/files/vault-enterprise.rpm
```

### 3. Verify secrets/

Make sure `secrets/` contains:
- `ca.pub`
- `vault-public.pub`
- `vault-private.key`
- `vault.hclic`

### 4. Verify the per-node configs

Make sure `config/environments/<env>/` contains a `.hcl` for each node listed in the inventory.

**Nonprod:** `config/environments/nonprod/config-voter-{1,2,3}.hcl`
**Production:** `config/environments/prod/config-voter-{1,2,3}.hcl` and `config-nonvoter-{4,5,6}.hcl`
**DR:** `config/environments/dr/config-voter-{1,2,3}.hcl`

### 5. Fill in the IPs in the inventory

Edit the target environment's inventory and replace `FILL_ME_IN` with the real IPs:

```bash
# bastion_ip is the public IP of the environment's bastion
# ansible_host are the private IPs of the Vault nodes
vi inventory/nonprod.yml
```

### 6. Install Ansible (once)

```bash
pip install ansible
```

---

## How to use

> **Important:** all commands below must be run from inside the `ansible-external/` directory.
> `ansible.cfg` is only loaded when it is in the current directory.

```bash
cd ansible-external
```

### Nonprod

```bash
# 1. SELinux policies (needed only once per node, or after a reinstall)
ansible-playbook -i inventory/nonprod.yml playbooks/01-selinux.yml

# 2. Install Vault Enterprise
ansible-playbook -i inventory/nonprod.yml playbooks/02-vault.yml
```

### Production

```bash
ansible-playbook -i inventory/production.yml playbooks/01-selinux.yml
ansible-playbook -i inventory/production.yml playbooks/02-vault.yml
```

### DR

```bash
ansible-playbook -i inventory/dr.yml playbooks/01-selinux.yml
ansible-playbook -i inventory/dr.yml playbooks/02-vault.yml
```

### Specific node (--limit)

```bash
# Run only on vault-nonprod-2
ansible-playbook -i inventory/nonprod.yml playbooks/02-vault.yml \
  --limit vault-nonprod-2
```

---

## After the playbooks

The `vault` service will stay in the `activating` state (waiting for unseal) — **this is expected**.

Init, unseal and cluster operations are done manually:

```bash
# Access the node via ProxyJump:
ssh -J ec2-user@<BASTION_IP> ec2-user@<VAULT_NODE_IP>

# Init (only on the first node of the cluster):
vault operator init

# Unseal on each node:
vault operator unseal <key>
```

See `../DR.md` for the GPG-based init/unseal and DR replication procedures.

---

## Post-playbook verification

```bash
# (run from inside ansible-external/)

# SELinux modules installed
ansible all -i inventory/nonprod.yml -m command \
  -a "semodule -lfull | grep vault" --become

# Service status (activating = waiting for unseal — expected)
ansible all -i inventory/nonprod.yml -m command \
  -a "systemctl status vault --no-pager" --become

# Config distributed correctly per node
ansible all -i inventory/nonprod.yml -m command \
  -a "cat /etc/vault.d/config.hcl" --become

# SELinux contexts on the files
ansible all -i inventory/nonprod.yml -m command \
  -a "ls -laZ /etc/vault.d/ /opt/vault/data /var/log/vault" --become
```

---

## Main variables (`group_vars/all.yml`)

| Variable | Default | Description |
|---|---|---|
| `bastion_ip` | `FILL_ME_IN` | Public IP of the bastion — **required** per inventory |
| `vault_selinux_version` | `1.0.0` | Version inserted into the `#VERSION#` placeholder in vault.te |
| `vault_selinux_source_dir` | `playbook_dir/../../selinux-config/policies` | Local source of the SELinux policy |
| `vault_selinux_packages_dir` | `playbook_dir/../files/selinux-packages/selinux-pkgs` | SELinux RPMs collected from the bastion |
| `vault_rpm_path` | `playbook_dir/../files/vault-enterprise.rpm` | Vault Enterprise RPM |
| `vault_secrets_dir` | `playbook_dir/../../secrets` | TLS certificates and license |
| `vault_config_base_dir` | `playbook_dir/../../config/environments` | Base of the pre-built configs |

`bastion_ip` is declared both in `group_vars/all.yml` (global fallback) and in each inventory
(`all.vars.bastion_ip`). The inventory value takes precedence.
