# secrets

Certificados TLS, chaves e licença do Vault. **Nada aqui é versionado** (exceto este README) —
o conteúdo é distribuído manualmente para os nós pela role Ansible `vault_install`.

## Arquivos esperados

| Arquivo                                  | Descrição                                                                                               |
| ---------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| `ca.pub`                                 | Certificado da CA que assina os certs do Vault (usado em `tls_client_ca_file` / `leader_ca_cert_file`). |
| `vault-public.pub`                       | Certificado do servidor Vault — SAN DNS `vault.domain` (sem IP SAN).                                    |
| `vault-private.key`                      | Chave privada do certificado do servidor.                                                               |
| `vault.hclic`                            | Licença do Vault Enterprise.                                                                            |
| `vault-public.pub` / `vault-private.key` | Par usado também como client cert na junção Raft (`leader_client_*`).                                   |

## Onde são consumidos

- **Ansible** — `vault_secrets_dir` (`group_vars/all.yml`) aponta para esta pasta; os certs e a
  licença são copiados para `/etc/vault.d/` em cada nó.
- **Configs HCL** (`config/environments/`) — referenciam os caminhos já no nó: `/etc/vault.d/ca.pub`,
  `/etc/vault.d/vault-public.pub`, `/etc/vault.d/vault-private.key`, `/etc/vault.d/vault.hclic`.

## Atenção

- Nunca commitar nada além deste README — o `.gitignore` já protege (`secrets/*` + exceção).
- Unseal keys e root tokens devem ficar criptografados (GPG) e armazenados fora do repositório.
- O certificado precisa do SAN DNS `vault.domain` para a replicação DR funcionar (ver `DR.md`).
