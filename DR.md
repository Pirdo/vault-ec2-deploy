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

### 1.3 — Initialize and unseal the DR cluster (temporary keys)

`sys/replication/dr/secondary/enable` is an authenticated write — it only works against a Vault that
is already **unsealed**. Since the DR cluster hasn't been initialized yet, it needs a **throwaway**
init just to reach that state. These keys are discarded a few steps later: enabling DR secondary mode
replaces the cluster's seal configuration with production's, per HashiCorp's docs —

> "Enabling replication will modify the secondary seal. If the secondary uses an auto seal, its
> recovery configuration and keys will be replaced; if it uses shamir, its **seal configuration and
> unseal keys will be replaced [with the primary's]**."
> — [Replication support in Vault](https://developer.hashicorp.com/vault/docs/enterprise/replication)

On the **DR cluster leader** (not yet initialized):

```bash
vault operator init -key-shares=1 -key-threshold=1 > /tmp/dr-throwaway-init.txt
vault operator unseal <the-single-key-from-the-file-above>
vault status        # Sealed: false — now the write below will succeed
```

> Don't bother with PGP/multiple holders here — this file and key are thrown away once Part 1.4
> completes. `rm /tmp/dr-throwaway-init.txt` once you've moved on.

### 1.4 — Enable the DR secondary on the DR cluster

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

This call replaces the DR cluster's seal configuration with production's. The throwaway key from 1.3
no longer works either way.

### 1.5 — Verify, then unseal the rest of the DR cluster

**Check this node's status first** — it may come back already unsealed (Vault can apply the seal
material it just received from production over the authenticated replication channel without a
manual key entry), or it may come back `Sealed: true` and need a manual unseal like any other node:

```bash
vault status
```

- **`Sealed: false` already** → nothing to do here. Calling `vault operator unseal` on this node in
  this state returns `path disabled in replication DR secondary mode` — that's expected, not an
  error to chase; the endpoint simply doesn't apply since there's nothing to unseal. Skip straight to
  the verification below.
- **`Sealed: true`** → unseal it now, using **production's** GPG-encrypted unseal keys (the same
  shares from [`INIT.md`](INIT.md#3-unseal-the-cluster) — decrypt and submit threshold of them):
  ```bash
  vault operator unseal $(cat keyshare1)
  vault operator unseal $(cat keyshare2)
  vault operator unseal $(cat keyshare3)
  vault status        # Sealed: false
  ```

Then verify replication:

```bash
# on DR
vault read sys/replication/dr/status
# expected: mode=secondary, state=stream-wals, connection_status=connected
```

> **The remaining DR nodes** (the ones that never went through 1.3/1.4) are genuinely sealed and
> uninitialized on their own — they didn't get anything over the replication channel yet. Unseal
> each of them manually with production's keys, exactly as in
> [`INIT.md` § 3.2](INIT.md#32-unseal-the-remaining-nodes-raft-followers). They join the DR cluster
> automatically via their `retry_join` config once unsealed.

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

## Automated snapshots to S3 (production)

Production ships scheduled Raft snapshots to S3 using Vault Enterprise's native **automated integrated
storage snapshots**. The S3 bucket, KMS key and IAM permissions are provisioned by Terraform
(`terraform/environments/production/snapshots.tf`); the schedule below is applied once on the
**active** node. Authentication uses the EC2 **instance profile** — no AWS keys are stored in Vault.

> Refs: [automated snapshots](https://developer.hashicorp.com/vault/docs/enterprise/automated-integrated-storage-snapshots) ·
> [API](https://developer.hashicorp.com/vault/api-docs/system/storage/raftautosnapshots) ·
> [EC2 instance-profile auth](https://support.hashicorp.com/hc/en-us/articles/5646282630163)

### 1. Get the Terraform outputs

```bash
cd terraform/environments/production
terraform output snapshot_bucket_name snapshot_bucket_region snapshot_kms_key_id
```

### 2. (Optional) Operator policy

Instead of the root token, a scoped policy is enough:

```hcl
# snapshot-admin.hcl
path "sys/storage/raft/snapshot-auto/config/*" {
  capabilities = ["create", "read", "update", "delete", "list"]
}
path "sys/storage/raft/snapshot-auto/status/*" {
  capabilities = ["read"]
}
```
```bash
vault policy write snapshot-admin snapshot-admin.hcl
```

### 3. Configure the schedule (on the active node)

On the production **active node** (post-unseal). Leave the AWS keys **empty** so Vault uses the EC2
instance profile via the metadata service:

```bash
vault write sys/storage/raft/snapshot-auto/config/prod-hourly \
  interval=1h \
  retain=24 \
  storage_type=aws-s3 \
  path_prefix=production \
  aws_s3_bucket=<snapshot_bucket_name> \
  aws_s3_region=us-east-1 \
  aws_s3_enable_kms=true \
  aws_s3_kms_key=<snapshot_kms_key_id>
```

- `interval` / `retain` — tune to your RPO (e.g. `24h` / `30`).
- `path_prefix` — folder within the bucket; `file_prefix` defaults to `vault-snapshot`.
- Omitting `aws_access_key_id` / `aws_secret_access_key` makes Vault use the AWS metadata service
  (the EC2 instance profile). Do **not** set static keys here.

### 4. Verify

```bash
vault read sys/storage/raft/snapshot-auto/status/prod-hourly   # last/next snapshot, no error
vault list sys/storage/raft/snapshot-auto/config
aws s3 ls s3://<snapshot_bucket_name>/production/               # *.snap objects after the 1st interval
```

### Restore (drill)

```bash
aws s3 cp s3://<snapshot_bucket_name>/production/<file>.snap .
vault operator raft snapshot restore <file>.snap               # on a target cluster
```

> **On-prem analog:** for a non-AWS S3 store (MinIO / ECS S3), add `aws_s3_endpoint=<url>` and
> `aws_s3_force_path_style=true`. This setup targets real AWS S3.
>
> **Replication note:** snapshots run only on the active node, and each cluster needs its own config.
> This runbook covers **production**; configure the DR cluster separately if you want DR snapshots.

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
