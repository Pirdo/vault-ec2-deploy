# vault-ec2-deploy

Infraestrutura para simular o Vault Enterprise on-premise (VMware) usando AWS EC2 —
três clusters (production, DR, nonprod) provisionados via Terraform e configurados via Ansible.

## Componentes

Cada diretório tem seu próprio README com detalhes:

| Componente | Descrição | Doc |
|---|---|---|
| `terraform/` | Provisionamento da infra AWS (VPCs, EC2, bastion, NLB, peering) | [terraform/README.md](terraform/README.md) |
| `ansible/` | Instalação e configuração do Vault Enterprise nos nós | [ansible/README.md](ansible/README.md) |
| `config/` | Configs HCL do Vault, um arquivo por nó, por ambiente | [config/README.md](config/README.md) |
| `selinux-config/` | Política SELinux para o Vault rodar enforcing no RHEL 9 | [selinux-config/README.md](selinux-config/README.md) |
| `secrets/` | Certificados TLS, chaves e licença (não versionado) | [secrets/README.md](secrets/README.md) |
| `DR.md` | Guia operacional de replicação e failover DR | [DR.md](DR.md) |

## Preparação

Arquivos com dados do ambiente **não são versionados** — copie os `.example` e preencha:

```bash
# Terraform — variáveis por ambiente
cp terraform/environments/<env>/terraform.tfvars.example \
   terraform/environments/<env>/terraform.tfvars

# Ansible — inventário por ambiente (IPs do bastion e dos nós)
cp ansible/inventory/<env>.yml.example ansible/inventory/<env>.yml

# Vault — config HCL, um arquivo por nó listado no inventory
cp config/environments/<env>/config-voter.hcl.example \
   config/environments/<env>/config-voter-1.hcl
```

Depois:
- Preencha os IPs reais nos arquivos copiados.
- Coloque em `secrets/` os certificados TLS, a CA, as chaves e a licença (`vault.hclic`).
- Coloque em `ansible/files/` os RPMs coletados do bastion — o RPM do Vault Enterprise
  e os pacotes SELinux (ver `ansible/README.md`).

## Ordem de execução

1. **Terraform** — provisionar a infra (ver `terraform/`)
2. **Ansible** — instalar SELinux e Vault (ver `ansible/README.md`)
3. **Init / unseal / replicação DR** — operações manuais (ver `DR.md`)
