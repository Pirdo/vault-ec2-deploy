# Vault Enterprise — DR Replication

Complete operations guide to configure, run failover and restore the Vault Enterprise DR replication topology.

---

## Architecture

| Cluster | Nodes | VPC | Region |
|---------|-------|-----|--------|
| Production | 6 voters | 10.0.0.0/16 | us-east-1 |
| DR | 3 voters | 10.1.0.0/16 | us-east-1 |

The two clusters communicate via **VPC Peering** on ports **8200** (API) and **8201** (cluster/replication).

---

## Prerequisites

Before any DR operation, verify:

- VPC peering active and routes configured on both sides
- Security groups allowing 8200/8201 traffic between `10.0.0.0/16` ↔ `10.1.0.0/16`
- SELinux modules installed on all nodes (`vault` + `vault_rhel9_fix`)
- TLS certificate with DNS SAN `vault.domain` (no IP SANs)
- `/etc/hosts` entry for `vault.domain` on the nodes that initiate replication connections

---

## Identify the leader

**Every write operation must be run on the active leader node.** Using a standby silently fails or has no effect.

```bash
# works without authentication, even in secondary mode
curl -sk https://localhost:8200/v1/sys/leader | python3 -m json.tool
```

The `leader_address` field indicates the active node. If `is_self: true`, you are already on the leader.

---

## Verify connectivity between clusters

Run from a **production** node to confirm the DR cluster is reachable before starting any replication operation.

**1. DNS resolution**
```bash
getent hosts vault.domain
# should return the DR leader's IP
```

**2. TCP connectivity on the replication ports**
```bash
# API port
nc -zv <dr-leader-ip> 8200

# cluster replication port
nc -zv <dr-leader-ip> 8201
```

**3. API reachable over TLS**
```bash
curl -sk https://vault.domain:8200/v1/sys/health \
  --cacert /etc/vault.d/ca.pub | python3 -m json.tool
```
Expected response: `"initialized": true, "sealed": false`.

**4. Check the TLS handshake (certificate diagnostics)**
```bash
openssl s_client -connect vault.domain:8200 \
  -CAfile /etc/vault.d/ca.pub </dev/null 2>&1 | grep -E "Verify|subject|issuer"
```
Expected: `Verify return code: 0 (ok)`.

> If any of these checks fail before starting replication, review: VPC peering,
> routes, security groups (ports 8200/8201 open between `10.0.0.0/16` and `10.1.0.0/16`),
> and the `/etc/hosts` entry for `vault.domain`.

---

## Part 1 — Enable DR replication (first time)

### 1.1 — Enable prod as DR primary

On the **production leader**:

```bash
vault write -f sys/replication/dr/primary/enable
```

### 1.2 — Generate an activation token for the secondary

```bash
vault write sys/replication/dr/primary/secondary-token id="dr-cluster"
```

Note the returned `wrapping_token`.

### 1.3 — Enable the DR secondary on the DR cluster

On the **DR cluster leader**, Vault will contact `vault.domain` to unwrap the token. The DR node must be able to resolve that hostname before running the command.

**Find the production leader's IP** (on your Mac):
```bash
curl -sk https://<any-prod-node-ip>:8200/v1/sys/leader \
  --cacert secrets/ca.pem | python3 -m json.tool
# note the leader_address field
```

**Add an entry to the DR leader's `/etc/hosts`:**
```bash
echo "<prod-leader-ip> vault.domain" | sudo tee -a /etc/hosts
```

**Verify resolution before continuing:**
```bash
getent hosts vault.domain
# should return the production IP
```

> If `getent` returns empty even with the `/etc/hosts` entry, the SELinux module
> `vault_rhel9_fix` may not be installed — it grants Vault permission to read
> `/etc/hosts` (Fix 7). Check with `sudo semodule -lfull | grep vault_rhel9_fix`.

**Enable the secondary:**
```bash
vault write sys/replication/dr/secondary/enable \
  token="<wrapping_token>" \
  primary_api_addr="https://vault.domain:8200" \
  ca_file="/etc/vault.d/ca.pub"
```

### 1.4 — Verify

```bash
# on DR
vault read sys/replication/dr/status
# expected: mode=secondary, state=stream-wals, connection_status=connected
```

---

## Part 2 — Failover (DR takes over as primary)

Use when production is unavailable and DR needs to take over.

### 2.1 — Stop all production nodes

```bash
sudo systemctl stop vault
```

### 2.2 — Generate a DR Operation Token on the DR cluster

The token must be generated on the cluster that will run the operation (DR itself), using the **DR** unseal keys.

**Start generation:**
```bash
vault operator generate-root -dr-token -init
```
Note the returned `OTP` and `Nonce`.

**Provide unseal keys until quorum is reached:**
```bash
vault operator generate-root -dr-token -nonce=<nonce>
# enter an unseal key when prompted
# repeat until "Complete: true"
```

**Decrypt an unseal key (if GPG-encrypted):**
```bash
echo "<base64-key>" | base64 -d | gpg --decrypt
```

**Decode the Encoded Token:**
```bash
vault operator generate-root \
  -dr-token \
  -decode=<encoded-token> \
  -otp=<otp>
```

### 2.3 — Promote DR to primary

```bash
vault write -f sys/replication/dr/secondary/promote \
  dr_operation_token=<decoded-token>
```

### 2.4 — Verify

```bash
vault read sys/replication/dr/status
# expected: mode=primary
```

DR now serves traffic normally. Point clients/load balancer to DR.

---

## Part 3 — Restore the topology (prod as DR secondary)

Run after the failover, once production is working again.

### 3.1 — Generate a secondary token on DR (now primary)

On the **DR leader**:

```bash
vault write sys/replication/dr/primary/secondary-token id="prod-as-secondary"
```

Note the `wrapping_token`.

### 3.2 — Start and unseal the production nodes

```bash
sudo systemctl start vault
```

Unseal each node with the production unseal keys:
```bash
vault operator unseal $(echo "<base64-key>" | base64 -d | gpg --decrypt)
# repeat until quorum
```

### 3.3 — Identify the production leader

```bash
curl -sk https://<node-ip>:8200/v1/sys/leader | python3 -m json.tool
```

### 3.4 — Generate a DR Operation Token on the production leader

The token must be generated on the cluster that will run `update-primary` — that is, on **production**, with the **production** unseal keys.

```bash
vault operator generate-root -dr-token -init
vault operator generate-root -dr-token -nonce=<nonce>
# provide keys until quorum
vault operator generate-root -dr-token -decode=<encoded-token> -otp=<otp>
```

### 3.5 — Register production as a DR secondary

On the **production leader**, the node needs to resolve `vault.domain` to reach DR (now primary). Add the entry pointing to the **DR leader** if it does not exist yet:

```bash
# find the DR leader
curl -sk https://<any-dr-node-ip>:8200/v1/sys/leader \
  --cacert secrets/ca.pem | python3 -m json.tool

# add it to the production leader's /etc/hosts
echo "<dr-leader-ip> vault.domain" | sudo tee -a /etc/hosts

# verify
getent hosts vault.domain
```

```bash
vault write sys/replication/dr/secondary/update-primary \
  dr_operation_token=<decoded-token> \
  token="<wrapping_token-from-step-3.1>" \
  primary_api_addr="https://vault.domain:8200" \
  ca_file="/etc/vault.d/ca.pub"
```

> **Note:** use `update-primary` (not `enable`) when the cluster has previously been in secondary mode.

### 3.6 — Verify

```bash
# on the production cluster
vault read sys/replication/dr/status
# expected: mode=secondary, state=stream-wals, connection_status=connected

# on the DR cluster
vault read sys/replication/dr/status
# expected: mode=primary, secondaries: [{id=prod-as-secondary, ...}]
```

---

## Useful commands

```bash
# replication status
vault read sys/replication/dr/status

# list registered secondaries (on the primary)
vault list sys/replication/dr/primary/secondary-token

# revoke a secondary (clear an old registration before re-enabling)
vault write -f sys/replication/dr/primary/revoke-secondary id="<id>"

# demote a primary to secondary (prepare to restore the original topology)
vault write -f sys/replication/dr/primary/demote
```

---

## Known pitfalls

| Problem | Cause | Solution |
|---------|-------|----------|
| `i/o timeout` when enabling the secondary | Production security group does not allow inbound from the DR CIDR | Add `peer_vpc_cidr = "10.1.0.0/16"` to `terraform.tfvars` and run `terraform apply` |
| `x509: cannot validate certificate` (IP SAN) | Certificate has no SAN for the node's IP | Use `primary_api_addr="https://vault.domain:8200"` (hostname) |
| `dial udp [::1]:53: socket: permission denied` | SELinux blocking the Go runtime's UDP socket | Install the `vault_rhel9_fix` module (Fix 8) |
| `lookup vault.domain: no such host` | `/etc/hosts` has no entry for `vault.domain` on the node initiating the connection | Add `<leader-ip> vault.domain` to `/etc/hosts` |
| `invalid dr operation token` | Token generated on the wrong cluster or expired | Generate the token **on the cluster that will run the command** |
| `path disabled in replication DR secondary mode` | Using `VAULT_TOKEN` instead of `dr_operation_token` | Pass `dr_operation_token=<token>` in the request body |
| `cluster is primary` when trying to `enable` as secondary | Cluster was still in primary mode | Run `vault write -f sys/replication/dr/primary/demote` first |
| `secondary cluster already activated` | Secondary ID already registered from a previous attempt | Revoke with `vault write -f sys/replication/dr/primary/revoke-secondary id="<id>"` |
| Command has no effect or returns an error | Run on a standby node | Identify the leader with `/v1/sys/leader` and retry on the correct node |
