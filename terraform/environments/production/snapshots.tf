# Automated Raft snapshots → S3 (production)
#
# Provisions the destination for Vault Enterprise automated integrated storage
# snapshots (sys/storage/raft/snapshot-auto with storage_type=aws-s3):
#   - a dedicated KMS key (SSE-KMS for the snapshots)
#   - a hardened, versioned S3 bucket
#   - an inline IAM policy on the Vault node role so the active node can write
#     snapshots using the EC2 instance profile (no static AWS keys)
#
# The snapshot schedule itself is applied to the active node via 'vault write
# sys/storage/raft/snapshot-auto/config/...' — see DR.md.
# Refs: https://developer.hashicorp.com/vault/api-docs/system/storage/raftautosnapshots
#       https://support.hashicorp.com/hc/en-us/articles/5646282630163

data "aws_caller_identity" "current" {}

locals {
  snapshot_bucket_name = coalesce(
    var.snapshot_bucket_name,
    "${var.project_name}-${local.environment}-vault-snapshots-${data.aws_caller_identity.current.account_id}"
  )
}

# KMS key — encrypts the snapshots at rest (SSE-KMS)
resource "aws_kms_key" "snapshots" {
  description             = "Vault Raft snapshot encryption — ${var.project_name}-${local.environment}"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  tags = {
    Name    = "${var.project_name}-${local.environment}-vault-snapshots-key"
    Purpose = "vault-raft-snapshots"
  }
}

resource "aws_kms_alias" "snapshots" {
  name          = "alias/${var.project_name}-${local.environment}-vault-snapshots"
  target_key_id = aws_kms_key.snapshots.key_id
}

# S3 bucket — snapshot storage
resource "aws_s3_bucket" "snapshots" {
  bucket        = local.snapshot_bucket_name
  force_destroy = false

  tags = {
    Name    = local.snapshot_bucket_name
    Purpose = "vault-raft-snapshots"
  }
}

# Versioning — recover an overwritten snapshot
resource "aws_s3_bucket_versioning" "snapshots" {
  bucket = aws_s3_bucket.snapshots.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Default encryption — SSE-KMS with the dedicated key
resource "aws_s3_bucket_server_side_encryption_configuration" "snapshots" {
  bucket = aws_s3_bucket.snapshots.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.snapshots.arn
    }
    bucket_key_enabled = true
  }
}

# Block all public access
resource "aws_s3_bucket_public_access_block" "snapshots" {
  bucket                  = aws_s3_bucket.snapshots.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Lifecycle — expire noncurrent versions (defense-in-depth on top of Vault 'retain')
resource "aws_s3_bucket_lifecycle_configuration" "snapshots" {
  bucket = aws_s3_bucket.snapshots.id

  rule {
    id     = "expire-noncurrent-snapshots"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

# Bucket policy — deny non-TLS access
data "aws_iam_policy_document" "snapshots_bucket_policy" {
  statement {
    sid    = "DenyNonTLS"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.snapshots.arn,
      "${aws_s3_bucket.snapshots.arn}/*",
    ]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "snapshots" {
  bucket = aws_s3_bucket.snapshots.id
  policy = data.aws_iam_policy_document.snapshots_bucket_policy.json

  depends_on = [aws_s3_bucket_public_access_block.snapshots]
}

# Inline IAM policy on the Vault node role — lets the active node write snapshots
# via the instance profile (no static keys). Scoped to this bucket + KMS key.
data "aws_iam_policy_document" "snapshots_access" {
  statement {
    sid    = "ListSnapshotBucket"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:ListBucketVersions",
    ]
    resources = [aws_s3_bucket.snapshots.arn]
  }

  statement {
    sid    = "ReadWriteSnapshots"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
    ]
    resources = ["${aws_s3_bucket.snapshots.arn}/*"]
  }

  statement {
    sid    = "SnapshotKmsEncryption"
    effect = "Allow"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:GenerateDataKey",
    ]
    resources = [aws_kms_key.snapshots.arn]
  }
}

resource "aws_iam_role_policy" "snapshots" {
  name   = "${var.project_name}-${local.environment}-vault-snapshots"
  role   = aws_iam_role.vault.id
  policy = data.aws_iam_policy_document.snapshots_access.json
}
