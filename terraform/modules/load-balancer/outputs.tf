output "nlb_dns_name" {
  description = "DNS name of the internal NLB — equivalent to the on-premise VIP"
  value       = aws_lb.vault.dns_name
}

output "nlb_arn" {
  value = aws_lb.vault.arn
}

output "target_group_arn" {
  value = aws_lb_target_group.vault_api.arn
}
