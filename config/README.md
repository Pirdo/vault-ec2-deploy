# config

Vault Enterprise HCL configuration files, **one per node**, organized by environment.
Ansible (the `vault_install` role) distributes the right file to each node as `/etc/vault.d/config.hcl`,
according to the `vault_config_file` mapping in the inventory.

## Structure

```
config/environments/
├── prod/
│   ├── config-voter.hcl.example      # voter template (committed)
│   ├── config-nonvoter.hcl.example   # non-voter template (committed)
│   ├── config-voter-{1,2,3}.hcl      # real nodes (gitignored)
│   └── config-nonvoter-{4,5,6}.hcl   # real nodes (gitignored)
├── dr/
│   ├── config-voter.hcl.example
│   └── config-voter-{1,2,3}.hcl
└── nonprod/
    ├── config-voter.hcl.example
    └── config-voter-{1,2,3}.hcl
```

## Voter vs Non-voter

| Type          | Counts toward quorum | Difference in the HCL                                          |
| ------------- | -------------------- | -------------------------------------------------------------- |
| **voter**     | Yes                  | —                                                              |
| **non-voter** | No                   | `retry_join_as_non_voter = true` in the `storage "raft"` block |

The production topology spreads across 3 Vault domains (availability zones or physical hosts):
1 voter + 1 non-voter each (3 domains = 6 nodes, 3 votes).

## Fields that change per node

- `api_addr`, `cluster_addr`, `listener.address`, `listener.cluster_address` → node's private IP
- `storage.raft.node_id` → unique id (`vault1`, `vault2`, ...)
- `retry_join` → one block per cluster peer, with each node's private IP

Common fields (TLS, license, telemetry) are identical across nodes.

## Usage

```bash
# Create each node's real config from the template
cp config/environments/prod/config-voter.hcl.example \
   config/environments/prod/config-voter-1.hcl
# Replace <NODE_PRIVATE_IP>, <NODE_ID> and replicate the retry_join blocks
```

Only the `*.hcl.example` files are versioned; the real `*.hcl` files (with IPs) are gitignored.
