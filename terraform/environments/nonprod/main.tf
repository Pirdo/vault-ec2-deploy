terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "vault-migration-terraform-state"
    key            = "vault-enterprise/nonprod/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "vault-terraform-state-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      ManagedBy   = "terraform"
      Project     = var.project_name
      Environment = "nonprod"
    }
  }
}

locals {
  environment = "nonprod"
  azs         = ["us-east-1a", "us-east-1b", "us-east-1c"]

  # 3 nodes, 1 voter per AZ — minimum Raft quorum, isolated VPC
  nodes = [
    { name = "vault-1", az = "us-east-1a", role = "voter" },
    { name = "vault-2", az = "us-east-1b", role = "voter" },
    { name = "vault-3", az = "us-east-1c", role = "voter" },
  ]
}

resource "aws_key_pair" "vault" {
  key_name   = "${var.project_name}-${local.environment}"
  public_key = var.key_pair_public_key
}

resource "aws_iam_role" "vault" {
  name = "${var.project_name}-${local.environment}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.vault.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "vault" {
  name = "${var.project_name}-${local.environment}-ec2-profile"
  role = aws_iam_role.vault.name
}

module "networking" {
  source = "../../modules/networking"

  vpc_cidr             = "10.2.0.0/16"
  environment          = local.environment
  project_name         = var.project_name
  azs                  = local.azs
  private_subnet_cidrs = ["10.2.1.0/24", "10.2.2.0/24", "10.2.3.0/24"]
  public_subnet_cidrs  = ["10.2.101.0/24", "10.2.102.0/24", "10.2.103.0/24"]
  admin_cidr           = var.admin_cidr
}

module "bastion" {
  source = "../../modules/bastion"

  environment       = local.environment
  project_name      = var.project_name
  subnet_id         = module.networking.public_subnet_ids[0]
  security_group_id = module.networking.bastion_sg_id
  key_pair_name     = aws_key_pair.vault.key_name
}

module "vault_cluster" {
  source = "../../modules/vault-cluster"

  environment               = local.environment
  project_name              = var.project_name
  nodes                     = local.nodes
  instance_type             = "m5.xlarge"
  security_group_id         = module.networking.vault_nodes_sg_id
  key_pair_name             = aws_key_pair.vault.key_name
  iam_instance_profile_name = aws_iam_instance_profile.vault.name

  # Smaller storage for nonprod
  data_volume_size = 100
  log_volume_size  = 20

  private_subnets_by_az = {
    "us-east-1a" = module.networking.private_subnet_ids[0]
    "us-east-1b" = module.networking.private_subnet_ids[1]
    "us-east-1c" = module.networking.private_subnet_ids[2]
  }
}

module "load_balancer" {
  source = "../../modules/load-balancer"

  environment         = local.environment
  project_name        = var.project_name
  vpc_id              = module.networking.vpc_id
  subnet_ids          = module.networking.private_subnet_ids
  target_instance_ids = module.vault_cluster.instance_ids
}
