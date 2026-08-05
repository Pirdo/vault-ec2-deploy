variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "vault"
}

variable "key_pair_public_key" {
  description = "Public SSH key content (e.g. contents of ~/.ssh/id_rsa.pub)"
  type        = string
  sensitive   = true
}

variable "admin_cidr" {
  description = "Your IP in CIDR notation for SSH access to the bastion (e.g. 203.0.113.10/32)"
  type        = string
}

variable "peer_vpc_cidr" {
  description = "Optional: CIDR of the DR VPC. Set after DR is deployed to allow Vault replication traffic."
  type        = string
  default     = ""
}

variable "dr_private_route_table_ids" {
  description = "Optional: private route table IDs from DR environment. Used to add the reverse route for peering."
  type        = list(string)
  default     = []
}

variable "snapshot_bucket_name" {
  description = "Optional: override the auto-generated S3 bucket name for Vault Raft snapshots (must be globally unique)."
  type        = string
  default     = ""
}
