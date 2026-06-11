# terraform

Provisionamento da infraestrutura AWS dos três clusters Vault (production, DR, nonprod).
State remoto em S3 + lock em DynamoDB (criados pelo `bootstrap`).

## Estrutura

```
terraform/
├── bootstrap/         # Backend de state: bucket S3 + DynamoDB + KMS (rodar 1ª vez)
├── environments/
│   ├── production/    # 6 nós (3 voters + 3 non-voters) — VPC 10.0.0.0/16
│   ├── dr/            # 3 nós voters — VPC 10.1.0.0/16 (peering com prod)
│   └── nonprod/       # 3 nós voters — VPC 10.2.0.0/16
└── modules/
    ├── networking/    # VPC, subnets pub/priv, IGW, route tables, security groups, peering
    ├── bastion/       # EC2 bastion em subnet pública + Elastic IP (RHEL 9)
    ├── vault-cluster/ # EC2 dos nós Vault + EBS (data/logs) + placement group (RHEL 9)
    └── load-balancer/ # NLB interno fronteando a API (8200) dos nós
```

## Componentes

| Componente | Descrição |
|---|---|
| `bootstrap` | Cria o bucket S3 (versionado, SSE-KMS, sem acesso público) e a tabela DynamoDB de lock. Roda uma única vez, antes de tudo. |
| `environments/<env>` | Compõe os módulos para um ambiente. Define VPC CIDR, AZs, topologia de nós e tipos de instância. Cada um tem seu próprio `terraform.tfvars`. |
| `modules/networking` | Rede base: VPC, 3 subnets privadas + 3 públicas, IGW, route tables e os security groups do bastion e dos nós. Configura VPC peering via `peer_vpc_cidr`. |
| `modules/bastion` | Host de salto (único ponto de entrada SSH) em subnet pública com EIP. |
| `modules/vault-cluster` | Instâncias EC2 dos nós Vault em subnets privadas, com volumes EBS dedicados para dados (Raft) e logs. |
| `modules/load-balancer` | Network Load Balancer interno distribuindo tráfego da API Vault entre os nós. |

## Uso

```bash
# 1. Backend de state (uma vez por conta AWS)
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars   # preencher
terraform init && terraform apply

# 2. Provisionar um ambiente
cd ../environments/production
cp terraform.tfvars.example terraform.tfvars    # preencher
terraform init && terraform apply

# IPs dos nós e do bastion saem nos outputs — usar para preencher o inventory Ansible
terraform output
```

> Ordem do peering DR↔prod: aplicar `production` primeiro, copiar os outputs
> (`vpc_id`, `private_route_table_ids`) para o `terraform.tfvars` do `dr`, então aplicar `dr`.

Os arquivos `terraform.tfvars` reais e o `.terraform/`/state são gitignored — apenas os
`terraform.tfvars.example` são versionados.
