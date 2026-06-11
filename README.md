# vault-ec2-deploy

Infrastructure to simulate on-premise Vault Enterprise (VMware) using AWS EC2 —
three clusters (production, DR, nonprod) provisioned with Terraform and configured with Ansible.

## Components

Each directory has its own README with details:

| Component | Description | Docs |
|---|---|---|
| `terraform/` | AWS infrastructure provisioning (VPCs, EC2, bastion, NLB, peering) | [terraform/README.md](terraform/README.md) |
| `ansible/` | Vault Enterprise installation and configuration on the nodes | [ansible/README.md](ansible/README.md) |
| `config/` | Vault HCL configs, one file per node, per environment | [config/README.md](config/README.md) |
| `selinux-config/` | SELinux policy to run Vault in enforcing mode on RHEL 9 | [selinux-config/README.md](selinux-config/README.md) |
| `secrets/` | TLS certificates, keys and license (not versioned) | [secrets/README.md](secrets/README.md) |
| `DR.md` | DR replication and failover operations guide | [DR.md](DR.md) |

## Setup

Files with environment-specific data are **not versioned** — copy the `.example` files and fill them in:

```bash
# Terraform — per-environment variables
cp terraform/environments/<env>/terraform.tfvars.example \
   terraform/environments/<env>/terraform.tfvars

# Ansible — per-environment inventory (bastion and node IPs)
cp ansible/inventory/<env>.yml.example ansible/inventory/<env>.yml

# Vault — HCL config, one file per node listed in the inventory
cp config/environments/<env>/config-voter.hcl.example \
   config/environments/<env>/config-voter-1.hcl
```

Then:
- Fill in the real IPs in the copied files.
- Place the TLS certificates, CA, keys and license (`vault.hclic`) in `secrets/`.
- Place the RPMs fetched from the bastion in `ansible/files/` — the Vault Enterprise RPM
  and the SELinux packages (see `ansible/README.md`).

## Execution order

1. **Terraform** — provision the infrastructure (see `terraform/`)
2. **Ansible** — install SELinux and Vault (see `ansible/README.md`)
3. **Init / unseal / DR replication** — manual operations (see `DR.md`)
