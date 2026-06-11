output "bastion_public_ip" {
  description = "SSH entry point: ssh -i <key> ec2-user@<this_ip>"
  value       = module.bastion.public_ip
}

output "vault_node_details" {
  description = "Private IPs, AZs and roles for all Vault DR nodes"
  value       = module.vault_cluster.node_details
}

output "nlb_dns_name" {
  description = "Internal NLB DNS for the DR cluster (port 8200)"
  value       = module.load_balancer.nlb_dns_name
}

output "vpc_id" {
  description = "Pass this to environments/production as prod_vpc_id... wait, this is DR vpc_id. Pass to prod as peer_vpc_id."
  value       = module.networking.vpc_id
}

output "vpc_cidr" {
  value = module.networking.vpc_cidr
}

output "private_route_table_ids" {
  value = module.networking.private_route_table_ids
}
