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
