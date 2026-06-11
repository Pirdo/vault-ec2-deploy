# Internal NLB — TCP listener on 8200 provides TLS passthrough (no TLS termination).
# Simulates the on-premise VIP/load balancer layer.
resource "aws_lb" "vault" {
  name               = "${var.project_name}-${var.environment}-nlb"
  internal           = true
  load_balancer_type = "network"
  subnets            = var.subnet_ids

  enable_deletion_protection       = false
  enable_cross_zone_load_balancing = true

  tags = merge(var.tags, {
    Name = "${var.project_name}-${var.environment}-nlb"
  })
}

resource "aws_lb_target_group" "vault_api" {
  name     = "${var.project_name}-${var.environment}-api-tg"
  port     = 8200
  protocol = "TCP"
  vpc_id   = var.vpc_id

  health_check {
    protocol            = "TCP"
    port                = "8200"
    healthy_threshold   = 3
    unhealthy_threshold = 3
    interval            = 10
  }

  tags = merge(var.tags, {
    Name = "${var.project_name}-${var.environment}-api-tg"
  })
}

resource "aws_lb_listener" "vault_api" {
  load_balancer_arn = aws_lb.vault.arn
  port              = 8200
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.vault_api.arn
  }
}

resource "aws_lb_target_group_attachment" "vault" {
  for_each = var.target_instance_ids

  target_group_arn = aws_lb_target_group.vault_api.arn
  target_id        = each.value
  port             = 8200
}
