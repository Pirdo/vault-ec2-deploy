output "public_ip" {
  description = "Elastic IP of the bastion host — use this for SSH access"
  value       = aws_eip.bastion.public_ip
}

output "instance_id" {
  value = aws_instance.bastion.id
}
