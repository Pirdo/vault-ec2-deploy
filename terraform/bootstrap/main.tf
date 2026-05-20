terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Backend local — intencional para este stage (inicialmente comentado).
  # Após o apply, será migrado para S3 com o comando:
  #   terraform init -migrate-state
  
  backend "s3" {
    bucket         = aws_s3_bucket.terraform_state.id
    key            = "vault-enterprise/bootstrap/terraform.tfstate"
    region         = aws.region
    encrypt        = true
    dynamodb_table = aws_dynamodb_table.terraform_state_lock.name
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = merge(var.common_tags, {
      ManagedBy   = "terraform"
      Project     = var.project_name
      Environment = var.environment
      Stage       = "bootstrap"
    })
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
