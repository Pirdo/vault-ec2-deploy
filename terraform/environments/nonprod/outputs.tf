output "bastion_public_ip" {
  description = "SSH entry point: ssh -i <key> ec2-user@<this_ip>"
  value       = module.bastion.public_ip
}

output "vault_node_details" {
  description = "Private IPs, AZs and roles for all nonprod Vault nodes"
  value       = module.vault_cluster.node_details
}

output "nlb_dns_name" {
  description = "Internal NLB DNS for the nonprod cluster (port 8200)"
  value       = module.load_balancer.nlb_dns_name
}

output "vpc_id" {
  value = module.networking.vpc_id
}
