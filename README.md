# vault-ec2-deploy

Infrastructure and configuration to deploy Vault Enterprise on RHEL 9 virtual machines —
three clusters (production, DR, nonprod), provisioned with Terraform and configured with Ansible.
The configuration (Ansible + SELinux) targets any RHEL 9 VM; the included Terraform provisions those
VMs on AWS EC2 as the reference implementation.

## Components

Each directory has its own README with details:

| Component | Description | Docs |
|---|---|---|
| `terraform/` | AWS infrastructure provisioning (VPCs, EC2, bastion, NLB, peering) | [terraform/README.md](terraform/README.md) |
| `ansible-external/` | Install/configure Vault from **outside**, over SSH through the bastion | [ansible-external/README.md](ansible-external/README.md) |
| `ansible-linux/` | Same install, but run **inside** the Linux node itself (no SSH) | [ansible-linux/README.md](ansible-linux/README.md) |
| `config/` | Vault HCL configs, one file per node, per environment | [config/README.md](config/README.md) |
| `selinux-config/` | SELinux policy to run Vault in enforcing mode on RHEL 9 | [selinux-config/README.md](selinux-config/README.md) |
| `secrets/` | TLS certificates, keys and license (not versioned) | [secrets/README.md](secrets/README.md) |
| `INIT.md` | Cluster init + PGP unseal + automated S3 snapshots | [INIT.md](INIT.md) |
| `DR.md` | DR replication and failover operations guide | [DR.md](DR.md) |

> **Two ways to run the install:** `ansible-external/` orchestrates the nodes remotely through the
> bastion (control machine → bastion → nodes). `ansible-linux/` runs the same roles locally on the
> node itself. Pick one depending on where you execute from.

## Setup

Files with environment-specific data are **not versioned** — copy the `.example` files and fill them in:

```bash
# Terraform — per-environment variables
cp terraform/environments/<env>/terraform.tfvars.example \
   terraform/environments/<env>/terraform.tfvars

# Ansible (external/bastion variant) — per-environment inventory (bastion and node IPs)
cp ansible-external/inventory/<env>.yml.example ansible-external/inventory/<env>.yml

# Vault — HCL config, one file per node listed in the inventory
cp config/environments/<env>/config-voter.hcl.example \
   config/environments/<env>/config-voter-1.hcl
```

Then:
- Fill in the real IPs in the copied files.
- Place the TLS certificates, CA, keys and license (`vault.hclic`) in `secrets/`.
- Place the RPMs fetched from the bastion in `ansible-external/files/` — the Vault Enterprise RPM
  and the SELinux packages (see [ansible-external/README.md](ansible-external/README.md)).

## Execution order

1. **Terraform** — provision the infrastructure (see `terraform/`)
2. **Ansible** — install SELinux and Vault, either remotely
   ([ansible-external/README.md](ansible-external/README.md)) or locally on the node
   ([ansible-linux/README.md](ansible-linux/README.md))
3. **Init / unseal / automated S3 snapshots** — manual operations (see [INIT.md](INIT.md))
4. **DR replication / failover** — manual operations (see [DR.md](DR.md))
