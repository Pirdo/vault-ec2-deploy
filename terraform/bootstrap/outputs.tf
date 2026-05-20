output "state_bucket_name" {
  description = "Nome do bucket S3 para o Terraform state."
  value       = aws_s3_bucket.terraform_state.id
}

output "state_bucket_arn" {
  description = "ARN do bucket S3 para o Terraform state."
  value       = aws_s3_bucket.terraform_state.arn
}

output "dynamodb_lock_table_name" {
  description = "Nome da tabela DynamoDB de lock."
  value       = aws_dynamodb_table.terraform_state_lock.name
}

output "kms_key_arn" {
  description = "ARN da chave KMS de criptografia do state."
  value       = aws_kms_key.terraform_state.arn
}

