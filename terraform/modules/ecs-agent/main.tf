# ============================================================
# ECS Cluster
# ============================================================

resource "aws_ecs_cluster" "main" {
  name = "${var.name_prefix}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled" # Container Insights: CPU, memory, network per task
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name       = aws_ecs_cluster.main.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 0
  }
}

# ============================================================
# CloudWatch Logs
# ============================================================

resource "aws_cloudwatch_log_group" "agent" {
  name              = "/ecs/${var.name_prefix}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

# ============================================================
# IAM — Task Execution Role
# Allows ECS to pull images from ECR and read secrets at launch
# ============================================================

resource "aws_iam_role" "task_execution" {
  name = "${var.name_prefix}-task-exec-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "task_execution_managed" {
  role       = aws_iam_role.task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "task_execution_secrets" {
  name = "${var.name_prefix}-exec-secrets"
  role = aws_iam_role.task_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadAgentSecrets"
        Effect = "Allow"
        Action = ["secretsmanager:GetSecretValue"]
        # Scoped to only this agent's secrets
        Resource = var.secret_arns
      },
      {
        Sid      = "DecryptWithKMS"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = var.kms_key_arn != null ? [var.kms_key_arn] : ["*"]
      }
    ]
  })
}

# ============================================================
# IAM — Task Role (agent's own permissions at runtime)
# ============================================================

resource "aws_iam_role" "task" {
  name = "${var.name_prefix}-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        ArnLike = {
          # Prevent confused-deputy attack — only tasks in this account
          "aws:SourceArn" = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
        }
      }
    }]
  })
}

# ============================================================
# Security Group — no ingress, HTTPS egress only
# ============================================================

resource "aws_security_group" "agent" {
  name        = "${var.name_prefix}-agent-sg"
  description = "Agent ECS tasks — no inbound, HTTPS outbound for API calls"
  vpc_id      = var.vpc_id

  egress {
    description = "HTTPS to internet (API calls, registry, secrets endpoint)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name_prefix}-agent-sg" }
}

# ============================================================
# ECS Task Definition
# ============================================================

resource "aws_ecs_task_definition" "agent" {
  family                   = "${var.name_prefix}-agent"
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.task.arn
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = tostring(var.cpu)
  memory                   = tostring(var.memory_mb)

  runtime_platform {
    cpu_architecture        = "X86_64"
    operating_system_family = "LINUX"
  }

  container_definitions = jsonencode([
    {
      name      = var.agent_name
      image     = var.image_uri
      essential = true

      # Plain non-sensitive environment variables
      environment = [
        for k, v in var.agent_env_vars : { name = k, value = v }
      ]

      # Sensitive values injected from Secrets Manager at task launch
      secrets = var.base_secret_arn != null ? [
        {
          name      = "AGENT_SECRET"
          valueFrom = var.base_secret_arn
        }
      ] : []

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.agent.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "agent"
        }
      }

      healthCheck = {
        command     = var.health_check_command
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 60 # Grace period for agent initialization (model loading, connect warmup)
      }

      portMappings = var.container_port != null ? [
        { containerPort = var.container_port, protocol = "tcp" }
      ] : []
    }
  ])
}

# ============================================================
# ECS Service
# ============================================================

resource "aws_ecs_service" "agent" {
  name            = "${var.name_prefix}-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.agent.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  # Rolling deploy: new tasks start before old ones stop
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.agent.id]
    assign_public_ip = false # Stay in private subnet, reach internet via NAT
  }

  # Auto-rollback: if new tasks fail health checks, revert to previous task definition
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  deployment_controller {
    type = "ECS"
  }

  lifecycle {
    # Auto-scaler and GitHub Actions manage these — Terraform drift on deploy is expected
    ignore_changes = [desired_count, task_definition]
  }
}

# ============================================================
# Auto Scaling
# ============================================================

resource "aws_appautoscaling_target" "agent" {
  max_capacity       = var.max_count
  min_capacity       = var.min_count
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.agent.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "cpu" {
  name               = "${var.name_prefix}-cpu-target"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.agent.resource_id
  scalable_dimension = aws_appautoscaling_target.agent.scalable_dimension
  service_namespace  = aws_appautoscaling_target.agent.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 70.0
    scale_in_cooldown  = 300 # 5 min cooldown on scale-in (avoid flapping)
    scale_out_cooldown = 60  # 1 min scale-out (respond quickly to load spikes)
  }
}

data "aws_caller_identity" "current" {}
