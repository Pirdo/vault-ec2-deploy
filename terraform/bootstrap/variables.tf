variable "aws_region" {
  description = "Região AWS."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Nome do projeto, usado como prefixo nos recursos."
  type        = string
  default     = "vault"
}

variable "environment" {
  description = "Nome do ambiente (ex: production, staging)."
  type        = string
  default     = "production"
}

variable "common_tags" {
  description = "Tags adicionais aplicadas a todos os recursos."
  type        = map(string)
  default     = {}
}

variable "state_bucket_name" {
  description = "Nome do bucket S3 para armazenar o Terraform state (globalmente único)."
  type        = string
}

variable "state_bucket_versioning" {
  description = "Habilitar versionamento no bucket de state (recomendado — permite recuperar states anteriores)."
  type        = bool
  default     = true
}

variable "dynamodb_table_name" {
  description = "Nome da tabela DynamoDB para lock do Terraform state."
  type        = string
  default     = "vault-terraform-state-lock"
}
