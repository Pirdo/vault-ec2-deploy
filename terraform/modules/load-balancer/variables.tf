variable "environment" {
  type = string
}

variable "project_name" {
  type    = string
  default = "vault"
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "Private subnet IDs for the internal NLB (one per AZ)"
  type        = list(string)
}

variable "target_instance_ids" {
  description = "Map of node name to EC2 instance ID. All nodes are registered — Vault handles active-node redirection internally."
  type        = map(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}
