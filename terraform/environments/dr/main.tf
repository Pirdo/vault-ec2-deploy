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
    key            = "vault-enterprise/dr/terraform.tfstate"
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
      Environment = "dr"
    }
  }
}

locals {
  environment    = "dr"
  dr_vpc_cidr    = "10.1.0.0/16"
  azs            = ["us-east-1a", "us-east-1b", "us-east-1c"]
  create_peering = var.prod_vpc_id != ""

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

  vpc_cidr             = local.dr_vpc_cidr
  environment          = local.environment
  project_name         = var.project_name
  azs                  = local.azs
  private_subnet_cidrs = ["10.1.1.0/24", "10.1.2.0/24", "10.1.3.0/24"]
  public_subnet_cidrs  = ["10.1.101.0/24", "10.1.102.0/24", "10.1.103.0/24"]
  admin_cidr           = var.admin_cidr
  peer_vpc_cidr        = local.create_peering ? var.prod_vpc_cidr : ""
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
  instance_type             = "m5.2xlarge"
  security_group_id         = module.networking.vault_nodes_sg_id
  key_pair_name             = aws_key_pair.vault.key_name
  iam_instance_profile_name = aws_iam_instance_profile.vault.name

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

# VPC Peering: DR (requester) -> Production (accepter)
# auto_accept = true works because both VPCs are in the same account and region
resource "aws_vpc_peering_connection" "dr_to_prod" {
  count = local.create_peering ? 1 : 0

  vpc_id      = module.networking.vpc_id
  peer_vpc_id = var.prod_vpc_id
  auto_accept = true

  tags = {
    Name = "${var.project_name}-dr-to-prod-peering"
  }
}

# Route in DR private route tables: DR -> prod CIDR via peering
resource "aws_route" "dr_to_prod" {
  count = local.create_peering ? length(module.networking.private_route_table_ids) : 0

  route_table_id            = module.networking.private_route_table_ids[count.index]
  destination_cidr_block    = var.prod_vpc_cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.dr_to_prod[0].id
}

# Return routes in production private route tables: prod -> DR CIDR via peering
resource "aws_route" "prod_to_dr" {
  count = local.create_peering ? length(var.prod_private_route_table_ids) : 0

  route_table_id            = var.prod_private_route_table_ids[count.index]
  destination_cidr_block    = local.dr_vpc_cidr
  vpc_peering_connection_id = aws_vpc_peering_connection.dr_to_prod[0].id
}
