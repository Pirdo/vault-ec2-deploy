variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "vault"
}

variable "key_pair_public_key" {
  description = "Public SSH key content"
  type        = string
  sensitive   = true
}

variable "admin_cidr" {
  description = "Your IP in CIDR notation for SSH access to the bastion"
  type        = string
}

variable "prod_vpc_id" {
  description = "VPC ID of the production environment. Required to create VPC peering. Get from: terraform output vpc_id (in environments/production)."
  type        = string
  default     = ""
}

variable "prod_vpc_cidr" {
  description = "CIDR of the production VPC (10.0.0.0/16 by default)"
  type        = string
  default     = "10.0.0.0/16"
}

variable "prod_private_route_table_ids" {
  description = "Private route table IDs from production. Used to add routes from prod -> DR. Get from: terraform output private_route_table_ids (in environments/production)."
  type        = list(string)
  default     = []
}
