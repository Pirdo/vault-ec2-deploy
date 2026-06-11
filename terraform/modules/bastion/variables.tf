variable "environment" {
  type = string
}

variable "project_name" {
  type    = string
  default = "vault"
}

variable "subnet_id" {
  description = "Public subnet ID to place the bastion in"
  type        = string
}

variable "security_group_id" {
  type = string
}

variable "key_pair_name" {
  type = string
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "tags" {
  type    = map(string)
  default = {}
}
