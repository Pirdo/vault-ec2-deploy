output "instance_ids" {
  description = "Map of node name to EC2 instance ID"
  value       = { for k, v in aws_instance.vault : k => v.id }
}

output "private_ips" {
  description = "Map of node name to private IP"
  value       = { for k, v in aws_instance.vault : k => v.private_ip }
}

output "node_details" {
  description = "Map of node name to useful attributes for inventory generation"
  value = {
    for k, v in aws_instance.vault : k => {
      instance_id = v.id
      private_ip  = v.private_ip
      az          = v.availability_zone
      role        = v.tags["VaultRole"]
      name        = v.tags["Name"]
    }
  }
}
