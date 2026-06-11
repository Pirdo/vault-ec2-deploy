variable "environment" {
  type = string
}

variable "project_name" {
  type    = string
  default = "vault"
}

variable "nodes" {
  description = "List of Vault node definitions. Each entry maps to one EC2 instance."
  type = list(object({
    name = string # e.g. "vault-1"
    az   = string # e.g. "us-east-1a"
    role = string # "voter" or "non-voter"
  }))
}

variable "instance_type" {
  description = "EC2 instance type. Use m5.2xlarge (8 vCPU/32 GB) for prod/DR, m5.xlarge for nonprod."
  type        = string
  default     = "m5.2xlarge"
}

variable "private_subnets_by_az" {
  description = "Map of AZ name to private subnet ID. Used to place each node in the correct AZ."
  type        = map(string)
}

variable "security_group_id" {
  type = string
}

variable "key_pair_name" {
  type = string
}

variable "iam_instance_profile_name" {
  description = "IAM instance profile to attach to all Vault nodes"
  type        = string
  default     = null
}

variable "data_volume_size" {
  description = "Size in GiB for /opt/vault/data (Raft storage)"
  type        = number
  default     = 200
}

variable "log_volume_size" {
  description = "Size in GiB for /var/log/vault"
  type        = number
  default     = 50
}

variable "data_volume_iops" {
  description = "Provisioned IOPS for the data EBS volume (gp3 minimum: 3000)"
  type        = number
  default     = 3000
}

variable "data_volume_throughput" {
  description = "Throughput in MiB/s for the data EBS volume"
  type        = number
  default     = 125
}

variable "tags" {
  type    = map(string)
  default = {}
}
