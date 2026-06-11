# Ansible — Vault Enterprise em RHEL 9

Playbooks para instalar o Vault Enterprise em clusters EC2 (nonprod, production, DR).  
Os nós **não têm acesso à internet** — todos os artefatos devem ser coletados do bastion antes de rodar.

---

## Estrutura

```
ansible/
├── ansible.cfg                   # ProxyJump via bastion, host_key_checking off
├── group_vars/all.yml            # Variáveis globais (caminhos, versões, ProxyJump)
├── inventory/
│   ├── nonprod.yml               # 3 voters (10.2.x.x)
│   ├── production.yml            # 6 nós: 3 voters + 3 non-voters (10.0.x.x)
│   └── dr.yml                    # 3 nós DR (IPs a preencher)
├── playbooks/
│   ├── 01-selinux.yml            # Instala políticas SELinux (rode primeiro)
│   └── 02-vault.yml              # Instala e configura o Vault Enterprise
├── roles/
│   ├── vault_selinux/
│   │   ├── tasks/main.yml
│   │   └── files/
│   │       └── vault_rhel9_fix.te   # Correções SELinux específicas do RHEL 9
│   └── vault_install/
│       ├── tasks/main.yml
│       └── files/
│           ├── vault.service        # Unit file systemd (estático)
│           └── vault.env            # VAULT_ADDR e VAULT_SKIP_VERIFY
└── files/
    ├── selinux-packages/            # .rpm dos pacotes SELinux (copiar do bastion)
    └── vault-enterprise.rpm         # RPM do Vault Enterprise (copiar do bastion)
```

---

## Pré-requisitos (feito uma vez por ambiente)

### 1. Coletar pacotes SELinux no bastion

```bash
# No bastion (via SSH):
sudo yumdownloader --downloadonly --downloaddir=/tmp/selinux-pkgs \
  policycoreutils-devel setools-console rpm-build \
  selinux-policy-devel selinux-policy-targeted \
  make checkpolicy

# De volta ao MacBook:
scp -r ec2-user@<BASTION_IP>:/tmp/selinux-pkgs/ ansible/files/selinux-packages/
```

### 2. Coletar o RPM do Vault Enterprise

```bash
# De volta ao MacBook (o RPM já deve estar no bastion da instalação anterior):
scp ec2-user@<BASTION_IP>:/tmp/vault-enterprise.rpm ansible/files/vault-enterprise.rpm
```

### 3. Verificar secrets/

Certifique-se de que `secrets/` contém:
- `ca.pub`
- `vault-public.pub`
- `vault-private.key`
- `vault.hclic`

### 4. Verificar configs por nó

Certifique-se de que `config/environments/<env>/` contém um `.hcl` para cada nó listado no inventory.

**Nonprod:** `config/environments/nonprod/config-voter-{1,2,3}.hcl`  
**Production:** `config/environments/prod/config-voter-{1,2,3}.hcl` e `config-nonvoter-{4,5,6}.hcl`  
**DR:** `config/environments/dr/config-voter-{1,2,3}.hcl`

### 5. Preencher IPs no inventory

Edite o inventory do ambiente alvo e substitua `FILL_ME_IN` pelos IPs reais:

```bash
# O bastion_ip é o IP público do bastion do ambiente
# Os ansible_host são os IPs privados dos nós Vault
vi inventory/nonprod.yml
```

### 6. Instalar Ansible (uma vez)

```bash
pip install ansible
```

---

## Como usar

> **Importante:** todos os comandos abaixo devem ser rodados de dentro do diretório `ansible/`.
> O `ansible.cfg` só é carregado quando está no diretório atual.

```bash
cd ansible
```

### Nonprod

```bash
# 1. Políticas SELinux (necessário apenas uma vez por nó ou após reinstall)
ansible-playbook -i inventory/nonprod.yml playbooks/01-selinux.yml

# 2. Instalar Vault Enterprise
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

### Nó específico (--limit)

```bash
# Rodar apenas em vault-nonprod-2
ansible-playbook -i inventory/nonprod.yml playbooks/02-vault.yml \
  --limit vault-nonprod-2
```

---

## Após os playbooks

O serviço `vault` ficará em estado `activating` (aguardando unseal) — **isso é esperado**.

Init, unseal e operações de cluster são feitos manualmente:

```bash
# Acesso ao nó via ProxyJump:
ssh -J ec2-user@<BASTION_IP> ec2-user@<VAULT_NODE_IP>

# Init (apenas no primeiro nó do cluster):
vault operator init

# Unseal em cada nó:
vault operator unseal <key>
```

---

## Verificação pós-playbook

```bash
# (rodar de dentro de ansible/)

# Módulos SELinux instalados
ansible all -i inventory/nonprod.yml -m command \
  -a "semodule -lfull | grep vault" --become

# Status do serviço (activating = aguardando unseal — esperado)
ansible all -i inventory/nonprod.yml -m command \
  -a "systemctl status vault --no-pager" --become

# Config distribuída corretamente por nó
ansible all -i inventory/nonprod.yml -m command \
  -a "cat /etc/vault.d/config.hcl" --become

# Contextos SELinux nos arquivos
ansible all -i inventory/nonprod.yml -m command \
  -a "ls -laZ /etc/vault.d/ /opt/vault/data /var/log/vault" --become
```

---

## Variáveis principais (`group_vars/all.yml`)

| Variável | Padrão | Descrição |
|---|---|---|
| `bastion_ip` | `FILL_ME_IN` | IP público do bastion — **obrigatório** por inventory |
| `vault_selinux_version` | `1.0.0` | Versão inserida no placeholder `#VERSION#` do vault.te |
| `vault_selinux_source_dir` | `playbook_dir/../../vault-selinux-policies-main` | Fonte local da política base HashiCorp |
| `vault_selinux_packages_dir` | `playbook_dir/../files/selinux-packages` | RPMs SELinux coletados do bastion |
| `vault_rpm_path` | `playbook_dir/../files/vault-enterprise.rpm` | RPM do Vault Enterprise |
| `vault_secrets_dir` | `playbook_dir/../../secrets` | Certificados TLS e licença |
| `vault_config_base_dir` | `playbook_dir/../../config/environments` | Base dos configs pré-montados |

O `bastion_ip` é declarado tanto no `group_vars/all.yml` (fallback global) quanto em cada inventory (`all.vars.bastion_ip`). O valor do inventory tem precedência.
