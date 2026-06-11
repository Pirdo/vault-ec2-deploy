# config

Arquivos de configuração HCL do Vault Enterprise, **um por nó**, organizados por ambiente.
O Ansible (role `vault_install`) distribui o arquivo certo para cada nó como `/etc/vault.d/config.hcl`,
conforme o mapeamento `vault_config_file` no inventory.

## Estrutura

```
config/environments/
├── prod/
│   ├── config-voter.hcl.example      # template voter (commitado)
│   ├── config-nonvoter.hcl.example   # template non-voter (commitado)
│   ├── config-voter-{1,2,3}.hcl      # nós reais (gitignored)
│   └── config-nonvoter-{4,5,6}.hcl   # nós reais (gitignored)
├── dr/
│   ├── config-voter.hcl.example
│   └── config-voter-{1,2,3}.hcl
└── nonprod/
    ├── config-voter.hcl.example
    └── config-voter-{1,2,3}.hcl
```

## Voter vs Non-voter

| Tipo | Conta para quorum | Diferença no HCL |
|---|---|---|
| **voter** | Sim | — |
| **non-voter** | Não | `retry_join_as_non_voter = true` no bloco `storage "raft"` |

A topologia de produção espelha um datacenter VMware com 3 hosts físicos: 1 voter + 1 non-voter
por AZ (3 AZs = 6 nós, 3 votos).

## Campos que mudam por nó

- `api_addr`, `cluster_addr`, `listener.address`, `listener.cluster_address` → IP privado do nó
- `storage.raft.node_id` → id único (`vault1`, `vault2`, ...)
- `retry_join` → um bloco por peer do cluster, com o IP privado de cada nó

Campos comuns (TLS, licença, telemetria) são idênticos entre os nós.

## Uso

```bash
# Criar o config real de cada nó a partir do template
cp config/environments/prod/config-voter.hcl.example \
   config/environments/prod/config-voter-1.hcl
# Substituir <NODE_PRIVATE_IP>, <NODE_ID> e replicar os blocos retry_join
```

Apenas os `*.hcl.example` são versionados; os `*.hcl` reais (com IPs) são gitignored.
