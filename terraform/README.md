# terraform

Provisions the virtual machines for the three Vault clusters (production, DR, nonprod).
This is the **AWS EC2** reference implementation — the VMs are EC2 instances; if you bring your own
RHEL 9 VMs (VMware, bare metal, etc.), skip this layer and go straight to Ansible.
Remote state in S3 + locking in DynamoDB (created by `bootstrap`).

## Structure

```
terraform/
├── bootstrap/         # State backend: S3 bucket + DynamoDB + KMS (run first)
├── environments/
│   ├── production/    # 6 nodes (3 voters + 3 non-voters) — VPC 10.0.0.0/16; snapshots.tf (S3 backups)
│   ├── dr/            # 3 voter nodes — VPC 10.1.0.0/16 (peered with prod)
│   └── nonprod/       # 3 voter nodes — VPC 10.2.0.0/16
└── modules/
    ├── networking/    # VPC, public/private subnets, IGW, route tables, security groups, peering
    ├── bastion/       # Bastion EC2 in a public subnet + Elastic IP (RHEL 9)
    ├── vault-cluster/ # Vault node EC2 + EBS (data/logs) + placement group (RHEL 9)
    └── load-balancer/ # Internal NLB fronting the node API (8200)
```

## Components

| Component | Description |
|---|---|
| `bootstrap` | Creates the S3 bucket (versioned, SSE-KMS, no public access) and the DynamoDB lock table. Runs once, before everything else. |
| `environments/<env>` | Composes the modules for an environment. Defines the VPC CIDR, AZs, node topology and instance types. Each one has its own `terraform.tfvars`. |
| `environments/production/snapshots.tf` | S3 bucket + KMS key + IAM for Vault Enterprise automated Raft snapshots (production). The schedule is applied on the active node — see [DR.md](../DR.md#automated-snapshots-to-s3-production). |
| `modules/networking` | Base network: VPC, 3 private + 3 public subnets, IGW, route tables and the bastion and node security groups. Sets up VPC peering via `peer_vpc_cidr`. |
| `modules/bastion` | Jump host (the single SSH entry point) in a public subnet with an EIP. |
| `modules/vault-cluster` | Vault node EC2 instances in private subnets, with dedicated EBS volumes for data (Raft) and logs. |
| `modules/load-balancer` | Internal Network Load Balancer distributing Vault API traffic across the nodes. |

## Usage

```bash
# 1. State backend (once per AWS account)
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars   # fill in
terraform init && terraform apply

# 2. Provision an environment
cd ../environments/production
cp terraform.tfvars.example terraform.tfvars    # fill in
terraform init && terraform apply

# Node and bastion IPs come out in the outputs — use them to fill the Ansible inventory
terraform output
```

> DR↔prod peering order: apply `production` first, copy its outputs
> (`vpc_id`, `private_route_table_ids`) into the `dr` `terraform.tfvars`, then apply `dr`.

The real `terraform.tfvars` files and `.terraform/`/state are gitignored — only the
`terraform.tfvars.example` files are versioned.
