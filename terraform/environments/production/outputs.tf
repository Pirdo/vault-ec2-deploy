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
