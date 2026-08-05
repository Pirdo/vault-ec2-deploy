output "bastion_public_ip" {
  description = "SSH entry point: ssh -i <key> ec2-user@<this_ip>"
  value       = module.bastion.public_ip
}

output "vault_node_details" {
  description = "Private IPs, AZs and roles for all Vault nodes"
  value       = module.vault_cluster.node_details
}

output "nlb_dns_name" {
  description = "Internal NLB DNS — equivalent to the on-premise VIP (port 8200)"
  value       = module.load_balancer.nlb_dns_name
}

output "vpc_id" {
  value = module.networking.vpc_id
}

output "vpc_cidr" {
  value = module.networking.vpc_cidr
}

output "private_route_table_ids" {
  description = "Pass these to the DR environment as prod_private_route_table_ids to enable VPC peering routes"
  value       = module.networking.private_route_table_ids
}

# --- Automated Raft snapshots (see snapshots.tf and DR.md) ---

output "snapshot_bucket_name" {
  description = "S3 bucket for Vault Raft snapshots — feed to aws_s3_bucket in the snapshot-auto config"
  value       = aws_s3_bucket.snapshots.id
}

output "snapshot_bucket_region" {
  description = "Region of the snapshot bucket — feed to aws_s3_region in the snapshot-auto config"
  value       = var.aws_region
}

output "snapshot_kms_key_id" {
  description = "KMS key id for snapshot encryption — feed to aws_s3_kms_key in the snapshot-auto config"
  value       = aws_kms_key.snapshots.key_id
}
