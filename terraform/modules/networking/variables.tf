variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
}

variable "environment" {
  description = "Environment name (production, dr, nonprod)"
  type        = string
}

variable "project_name" {
  description = "Project name prefix for resource naming"
  type        = string
  default     = "vault"
}

variable "azs" {
  description = "List of Availability Zones to use (must have 3)"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets, one per AZ"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets, one per AZ (bastion only)"
  type        = list(string)
}

variable "admin_cidr" {
  description = "CIDR block allowed to SSH into the bastion host"
  type        = string
}

variable "peer_vpc_cidr" {
  description = "CIDR of a peered VPC (e.g. DR or prod). Added to Vault node SG ingress rules for ports 8200/8201. Leave empty if not peering."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Additional tags applied to all resources in this module"
  type        = map(string)
  default     = {}
}
