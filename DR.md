# Vault Enterprise — DR Replication

Guia operacional completo para configurar, executar failover e restaurar a topologia de replicação DR do Vault Enterprise.

---

## Arquitetura

| Cluster | Nós | VPC | Região |
|---------|-----|-----|--------|
| Production | 6 voters | 10.0.0.0/16 | us-east-1 |
| DR | 3 voters | 10.1.0.0/16 | us-east-1 |

Os dois clusters se comunicam via **VPC Peering** nas portas **8200** (API) e **8201** (cluster/replicação).

---

## Pré-requisitos

Antes de qualquer operação de DR, verifique:

- VPC peering ativo e rotas configuradas em ambos os lados
- Security groups permitindo tráfego 8200/8201 entre `10.0.0.0/16` ↔ `10.1.0.0/16`
- Módulos SELinux instalados em todos os nós (`vault` + `vault_rhel9_fix`)
- Certificado TLS com SAN DNS `vault.domain` (sem IP SANs)
- Entrada `/etc/hosts` para `vault.domain` nos nós que iniciam conexões de replicação

---

## Identificar o leader

**Toda operação de escrita deve ser executada no nó leader ativo.** Usar um standby silencia o erro ou não tem efeito.

```bash
# funciona sem autenticação, mesmo em modo secondary
curl -sk https://localhost:8200/v1/sys/leader | python3 -m json.tool
```

O campo `leader_address` indica o nó ativo. Se `is_self: true`, você já está no leader.

---

## Verificar conectividade entre clusters

Execute a partir de um nó de **produção** para confirmar que o cluster DR está acessível antes de iniciar qualquer operação de replicação.

**1. Resolução de DNS**
```bash
getent hosts vault.domain
# deve retornar o IP do leader DR
```

**2. Conectividade TCP nas portas de replicação**
```bash
# porta API
nc -zv <ip-leader-dr> 8200

# porta de replicação cluster
nc -zv <ip-leader-dr> 8201
```

**3. API acessível via TLS**
```bash
curl -sk https://vault.domain:8200/v1/sys/health \
  --cacert /etc/vault.d/ca.pub | python3 -m json.tool
```
Retorno esperado: `"initialized": true, "sealed": false`.

**4. Verificar handshake TLS (diagnóstico de certificado)**
```bash
openssl s_client -connect vault.domain:8200 \
  -CAfile /etc/vault.d/ca.pub </dev/null 2>&1 | grep -E "Verify|subject|issuer"
```
Esperado: `Verify return code: 0 (ok)`.

> Se algum desses checks falhar antes de iniciar a replicação, revise: VPC peering,
> rotas, security groups (portas 8200/8201 liberadas entre `10.0.0.0/16` e `10.1.0.0/16`),
> e a entrada `/etc/hosts` para `vault.domain`.

---

## Parte 1 — Ativar replicação DR (primeira vez)

### 1.1 — Habilitar prod como DR primary

No **leader de produção**:

```bash
vault write -f sys/replication/dr/primary/enable
```

### 1.2 — Gerar token de ativação para o secondary

```bash
vault write sys/replication/dr/primary/secondary-token id="dr-cluster"
```

Anote o `wrapping_token` retornado.

### 1.3 — Habilitar DR secondary no cluster de DR

No **leader do cluster DR**, o Vault vai contatar `vault.domain` para fazer o unwrap do token. O nó DR precisa conseguir resolver esse hostname antes de executar o comando.

**Descobrir o IP do leader de produção** (no seu Mac):
```bash
curl -sk https://<ip-qualquer-no-prod>:8200/v1/sys/leader \
  --cacert secrets/ca.pem | python3 -m json.tool
# anote o campo leader_address
```

**Adicionar entrada no `/etc/hosts` do leader DR:**
```bash
echo "<ip-leader-prod> vault.domain" | sudo tee -a /etc/hosts
```

**Verificar resolução antes de continuar:**
```bash
getent hosts vault.domain
# deve retornar o IP de produção
```

> Se `getent` retornar vazio mesmo com a entrada em `/etc/hosts`, o módulo SELinux
> `vault_rhel9_fix` pode não estar instalado — ele concede ao Vault permissão de ler
> `/etc/hosts` (Fix 7). Verifique com `sudo semodule -lfull | grep vault_rhel9_fix`.

**Habilitar o secondary:**
```bash
vault write sys/replication/dr/secondary/enable \
  token="<wrapping_token>" \
  primary_api_addr="https://vault.domain:8200" \
  ca_file="/etc/vault.d/ca.pub"
```

### 1.4 — Verificar

```bash
# no DR
vault read sys/replication/dr/status
# esperado: mode=secondary, state=stream-wals, connection_status=connected
```

---

## Parte 2 — Failover (DR assume como primary)

Use quando a produção está indisponível e o DR precisa assumir.

### 2.1 — Parar todos os nós de produção

```bash
sudo systemctl stop vault
```

### 2.2 — Gerar DR Operation Token no cluster DR

O token deve ser gerado no cluster que vai executar a operação (o próprio DR), usando as unseal keys **do DR**.

**Iniciar geração:**
```bash
vault operator generate-root -dr-token -init
```
Anote o `OTP` e o `Nonce` retornados.

**Fornecer unseal keys até atingir o quorum:**
```bash
vault operator generate-root -dr-token -nonce=<nonce>
# informe uma unseal key quando solicitado
# repita até "Complete: true"
```

**Descriptografar unseal key (se criptografada com GPG):**
```bash
echo "<chave-base64>" | base64 -d | gpg --decrypt
```

**Decodificar o Encoded Token:**
```bash
vault operator generate-root \
  -dr-token \
  -decode=<encoded-token> \
  -otp=<otp>
```

### 2.3 — Promover DR a primary

```bash
vault write -f sys/replication/dr/secondary/promote \
  dr_operation_token=<token-decodificado>
```

### 2.4 — Verificar

```bash
vault read sys/replication/dr/status
# esperado: mode=primary
```

O DR agora serve tráfego normalmente. Aponte clientes/load balancer para o DR.

---

## Parte 3 — Restaurar topologia (prod como secondary do DR)

Execute após o failover, quando produção voltar a funcionar.

### 3.1 — Gerar token de secondary no DR (agora primary)

No **leader do DR**:

```bash
vault write sys/replication/dr/primary/secondary-token id="prod-as-secondary"
```

Anote o `wrapping_token`.

### 3.2 — Iniciar e unseal os nós de produção

```bash
sudo systemctl start vault
```

Unseal cada nó com as unseal keys de produção:
```bash
vault operator unseal $(echo "<chave-base64>" | base64 -d | gpg --decrypt)
# repetir até quorum
```

### 3.3 — Identificar o leader de produção

```bash
curl -sk https://<ip-do-no>:8200/v1/sys/leader | python3 -m json.tool
```

### 3.4 — Gerar DR Operation Token no leader de produção

O token deve ser gerado no cluster que vai executar `update-primary` — ou seja, em **produção**, com as unseal keys **de produção**.

```bash
vault operator generate-root -dr-token -init
vault operator generate-root -dr-token -nonce=<nonce>
# fornecer keys até quorum
vault operator generate-root -dr-token -decode=<encoded-token> -otp=<otp>
```

### 3.5 — Registrar produção como secondary do DR

No **leader de produção**, o nó precisa resolver `vault.domain` para alcançar o DR (agora primary). Adicione a entrada apontando para o **leader do DR** caso ainda não exista:

```bash
# descobrir o leader do DR
curl -sk https://<ip-qualquer-no-dr>:8200/v1/sys/leader \
  --cacert secrets/ca.pem | python3 -m json.tool

# adicionar no /etc/hosts do leader de produção
echo "<ip-leader-dr> vault.domain" | sudo tee -a /etc/hosts

# verificar
getent hosts vault.domain
```

```bash
vault write sys/replication/dr/secondary/update-primary \
  dr_operation_token=<token-decodificado> \
  token="<wrapping_token-do-passo-3.1>" \
  primary_api_addr="https://vault.domain:8200" \
  ca_file="/etc/vault.d/ca.pub"
```

> **Nota:** use `update-primary` (não `enable`) quando o cluster já esteve em modo secondary anteriormente.

### 3.6 — Verificar

```bash
# no cluster de produção
vault read sys/replication/dr/status
# esperado: mode=secondary, state=stream-wals, connection_status=connected

# no cluster DR
vault read sys/replication/dr/status
# esperado: mode=primary, secondaries: [{id=prod-as-secondary, ...}]
```

---

## Comandos úteis

```bash
# status de replicação
vault read sys/replication/dr/status

# listar secondaries registrados (no primary)
vault list sys/replication/dr/primary/secondary-token

# revogar secondary (limpar registro antigo antes de re-ativar)
vault write -f sys/replication/dr/primary/revoke-secondary id="<id>"

# rebaixar primary a secondary (preparar para restaurar topologia original)
vault write -f sys/replication/dr/primary/demote
```

---

## Armadilhas conhecidas

| Problema | Causa | Solução |
|----------|-------|---------|
| `i/o timeout` ao ativar secondary | Security group de produção não permite entrada do CIDR do DR | Adicionar `peer_vpc_cidr = "10.1.0.0/16"` em `terraform.tfvars` e `terraform apply` |
| `x509: cannot validate certificate` (IP SAN) | Certificado não tem SAN para o IP do nó | Usar `primary_api_addr="https://vault.domain:8200"` (hostname) |
| `dial udp [::1]:53: socket: permission denied` | SELinux bloqueando socket UDP do Go runtime | Instalar módulo `vault_rhel9_fix` (Fix 8) |
| `lookup vault.domain: no such host` | `/etc/hosts` sem entrada para `vault.domain` no nó que inicia a conexão | Adicionar `<IP-do-leader> vault.domain` em `/etc/hosts` |
| `invalid dr operation token` | Token gerado no cluster errado ou expirado | Gerar o token **no cluster que vai executar o comando** |
| `path disabled in replication DR secondary mode` | Tentando usar `VAULT_TOKEN` em vez de `dr_operation_token` | Passar `dr_operation_token=<token>` no body da requisição |
| `cluster is primary` ao tentar `enable` como secondary | Cluster ainda estava em modo primary | Executar `vault write -f sys/replication/dr/primary/demote` primeiro |
| `secondary cluster already activated` | ID de secondary já registrado de tentativa anterior | Revogar com `vault write -f sys/replication/dr/primary/revoke-secondary id="<id>"` |
| Comando não tem efeito ou retorna erro | Executado em nó standby | Identificar o leader com `/v1/sys/leader` e repetir no nó correto |
