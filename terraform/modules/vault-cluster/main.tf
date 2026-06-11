data "aws_ami" "rhel9" {
  most_recent = true
  owners      = ["888995627335"] # Red Hat, Inc.

  filter {
    name   = "name"
    values = ["hc-base-rhel-9-x86_64*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  nodes_map = { for n in var.nodes : n.name => n }

  # Sort AZs alphabetically so partition assignment is deterministic:
  # AZ index 0 -> partition 1, index 1 -> partition 2, index 2 -> partition 3
  sorted_azs      = sort(keys(var.private_subnets_by_az))
  az_to_partition = { for i, az in local.sorted_azs : az => i + 1 }
}

# Partition placement group simulates VMware hard anti-affinity (one partition per physical host).
# Each partition maps to one AZ: 2 nodes (voter + non-voter) share the same partition/host.
resource "aws_placement_group" "vault" {
  name            = "${var.project_name}-${var.environment}-vault-pg"
  strategy        = "partition"
  partition_count = 3

  tags = merge(var.tags, {
    Name = "${var.project_name}-${var.environment}-vault-pg"
  })
}

resource "aws_instance" "vault" {
  for_each = local.nodes_map

  ami                        = data.aws_ami.rhel9.id
  instance_type              = var.instance_type
  subnet_id                  = var.private_subnets_by_az[each.value.az]
  vpc_security_group_ids     = [var.security_group_id]
  key_name                   = var.key_pair_name
  iam_instance_profile       = var.iam_instance_profile_name
  placement_group            = aws_placement_group.vault.id
  placement_partition_number = local.az_to_partition[each.value.az]

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    hostname = "${var.project_name}-${var.environment}-${each.key}"
  })

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 50
    encrypted             = true
    delete_on_termination = true
  }

  tags = merge(var.tags, {
    Name      = "${var.project_name}-${var.environment}-${each.key}"
    Role      = "vault-${each.value.role}"
    VaultRole = each.value.role
    AZ        = each.value.az
  })

  lifecycle {
    ignore_changes = [user_data]
  }
}

# /opt/vault/data — Raft integrated storage (simulates SAN Dell LUN)
resource "aws_ebs_volume" "data" {
  for_each = local.nodes_map

  availability_zone = each.value.az
  size              = var.data_volume_size
  type              = "gp3"
  iops              = var.data_volume_iops
  throughput        = var.data_volume_throughput
  encrypted         = true

  tags = merge(var.tags, {
    Name      = "${var.project_name}-${var.environment}-${each.key}-data"
    MountPath = "/opt/vault/data"
  })
}

# /var/log/vault — audit and operational logs
resource "aws_ebs_volume" "logs" {
  for_each = local.nodes_map

  availability_zone = each.value.az
  size              = var.log_volume_size
  type              = "gp3"
  encrypted         = true

  tags = merge(var.tags, {
    Name      = "${var.project_name}-${var.environment}-${each.key}-logs"
    MountPath = "/var/log/vault"
  })
}

resource "aws_volume_attachment" "data" {
  for_each = local.nodes_map

  device_name  = "/dev/sdb"
  volume_id    = aws_ebs_volume.data[each.key].id
  instance_id  = aws_instance.vault[each.key].id
  force_detach = false
}

resource "aws_volume_attachment" "logs" {
  for_each = local.nodes_map

  device_name  = "/dev/sdc"
  volume_id    = aws_ebs_volume.logs[each.key].id
  instance_id  = aws_instance.vault[each.key].id
  force_detach = false
}
