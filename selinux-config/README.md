# selinux-config

Política SELinux para o Vault Enterprise em RHEL 9. Consolida os arquivos de política e os scripts de build/instalação em um único lugar.

## Estrutura

```
selinux-config/
├── package.sh            # Instala dependências e executa vault.sh
├── vault.sh              # Compila e instala os módulos SELinux
└── policies/
    ├── vault.te          # Política principal (domínio vault_t)
    ├── vault.fc          # File contexts — associa caminhos aos tipos SELinux
    ├── vault.if          # Interface — expõe macros para outros módulos
    └── vault_rhel9_fix.te  # Correções específicas para RHEL 9
```

---

## Arquivos

### `package.sh`

Ponto de entrada. Responsável por:

1. Instalar as dependências de build via `yum` (`policycoreutils-devel`, `setools-console`, `rpm-build`, `selinux-policy-devel`, `selinux-policy-targeted`)
2. Substituir o placeholder `#VERSION#` em `policies/vault.te` pela versão definida em `HC_VERSION`
3. Chamar `vault.sh` para compilar e instalar os módulos

### `vault.sh`

Executa a pipeline completa de build e instalação:

1. Compila `vault.te` -> `vault.pp` via `make`
2. Instala o módulo principal com `semodule -i vault.pp`
3. Gera a man page com `sepolicy manpage`
4. Executa `restorecon` nos diretórios do Vault (`/usr/bin/vault`, `/var/log/vault`, `/opt/vault`, `/etc/vault.d`)
5. Registra a porta 8201 com `semanage port`
6. Compila e instala `vault_rhel9_fix.te` via `checkmodule` + `semodule_package` + `semodule -i`

Suporta o argumento `--update`: busca AVCs novos no audit log desde a última modificação de `vault.te` e oferece adicioná-los à política via `audit2allow`.

### `policies/vault.te`

Política SELinux principal, upstream HashiCorp. Define o domínio `vault_t` e as permissões base do processo Vault: acesso a arquivos de configuração, dados Raft, logs, sockets systemd e booleans de rede.

Contém o placeholder `#VERSION#` na primeira linha (`policy_module(vault, #VERSION#)`), substituído pelo `package.sh` antes do build.

### `policies/vault.fc`

File Context — mapeia caminhos do sistema operacional para tipos SELinux:

| Caminho             | Tipo SELinux          |
| ------------------- | --------------------- |
| `/usr/bin/vault`    | `vault_exec_t`        |
| `/opt/vault/**`     | `vault_sys_content_t` |
| `/etc/vault.d/**`   | `vault_conf_t`        |
| `/var/log/vault/**` | `vault_log_t`         |

### `policies/vault.if`

Interface SELinux — expõe macros para outros módulos referenciarem o domínio `vault_t`:

- `vault_domtrans`: permite transição de domínio para `vault_t`
- `vault_exec`: permite executar o binário do Vault sem transição de domínio

### `policies/vault_rhel9_fix.te`

Módulo complementar com correções necessárias para RHEL 9. A política upstream (vault.te) foi escrita para RHEL 7/8 e não cobre comportamentos específicos do RHEL 9. Este módulo adiciona:

| Fix | Problema                                                               | Solução                                                |
| --- | ---------------------------------------------------------------------- | ------------------------------------------------------ |
| 1   | systemd não consegue ler `vault.env`                                   | `allow init_t vault_conf_t:file { read open getattr }` |
| 1b  | Vault não consegue abrir `/etc/vault.d/`                               | `allow vault_t vault_conf_t:dir { getattr search }`    |
| 1c  | Vault não consegue escrever snapshots Raft em `/opt/vault/data`        | Permissões de dir/file em `vault_sys_content_t`        |
| 1d  | Vault não consegue escrever no audit log `/var/log/vault/`             | Permissões de dir/file em `vault_log_t`                |
| 2   | Go usa `write()` em vez de `sendto()` no socket unix_dgram             | `allow vault_t self:unix_dgram_socket write`           |
| 3   | `sd_notify` falha — socket systemd tem tipo `init_var_run_t` no RHEL 9 | Permissões em `init_t` e `init_var_run_t`              |
| 4   | Go runtime não consegue ler cgroups v2 (`cpu.max`)                     | `allow vault_t cgroup_t:file { read open getattr }`    |
| 5   | Vault não consegue escrever no socket rsyslog (`syslogd_var_run_t`)    | `allow vault_t syslogd_var_run_t:sock_file write`      |
| 6   | Vault Enterprise extrai libs CGO para `/tmp` em runtime                | Permissões completas de dir/file em `tmp_t`            |
| 7   | Vault não consegue ler `/etc/hosts` e `/etc/resolv.conf`               | `allow vault_t net_conf_t:file { getattr read open }`  |
| 8   | Go runtime não consegue abrir socket UDP para resolução DNS            | `allow vault_t self:udp_socket { create connect ... }` |

---

## Como executar

### Pré-requisitos

- RHEL 9
- Acesso root
- Vault instalado em `/usr/bin/vault` (o script não instala o Vault)

### Instalação

Execute a partir da raiz do repositório:

```bash
sudo bash selinux-config/package.sh
```

Para especificar uma versão de módulo diferente de `0.0.1`:

```bash
sudo HC_VERSION=2.1 bash selinux-config/package.sh
```

### Verificação

Após a instalação, confirme que ambos os módulos estão carregados:

```bash
sudo semodule -lfull | grep vault
```

Saída esperada:

```
200 vault             pp
200 vault_rhel9_fix   pp
```

### Atualizar política com novos AVCs

Se o audit log registrar negações (`avc: denied`) após a instalação, adicione as permissões faltantes:

```bash
sudo bash selinux-config/vault.sh --update
```

O script busca AVCs desde a última modificação de `vault.te`, exibe as regras geradas por `audit2allow` e pergunta se devem ser adicionadas à política antes de recompilar.
