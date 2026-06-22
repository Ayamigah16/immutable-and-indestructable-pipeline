###############################################################################
# ECR Repository — Immutable Tags + Image Scanning
###############################################################################

resource "aws_ecr_repository" "this" {
  name                 = var.repository_name
  image_tag_mutability = "IMMUTABLE"  # core requirement: tags cannot be overwritten

  image_scanning_configuration {
    scan_on_push = true  # every push triggers an Amazon Inspector scan
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = var.kms_key_arn != "" ? var.kms_key_arn : null
  }

  tags = merge(var.tags, {
    Name        = var.repository_name
    Immutable   = "true"
    ScanOnPush  = "true"
  })
}

###############################################################################
# Lifecycle Policy — prune untagged images after 14 days, keep last 20 tagged
###############################################################################

resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Remove untagged images after 14 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 14
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep last 20 tagged images"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["sha-", "v"]
          countType     = "imageCountMoreThan"
          countNumber   = 20
        }
        action = { type = "expire" }
      }
    ]
  })
}

###############################################################################
# Repository Policy — allow CI/CD principal to push/pull
###############################################################################

data "aws_caller_identity" "current" {}

resource "aws_ecr_repository_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCICDPush"
        Effect = "Allow"
        Principal = {
          AWS = var.cicd_role_arns
        }
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability",
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeImages",
          "ecr:DescribeImageScanFindings",
          "ecr:ListImages",
        ]
      },
      {
        Sid    = "DenyMutableTagOverwrite"
        Effect = "Deny"
        Principal = "*"
        Action    = ["ecr:PutImage"]
        Condition = {
          StringEquals = {
            "ecr:ImageTagStatus" = "TAGGED"
          }
        }
      }
    ]
  })
}

###############################################################################
# CloudWatch Alarm — alert on HIGH/CRITICAL findings
###############################################################################

resource "aws_cloudwatch_event_rule" "ecr_scan_findings" {
  name        = "${var.repository_name}-scan-findings"
  description = "Trigger on ECR image scan HIGH/CRITICAL findings"

  event_pattern = jsonencode({
    source      = ["aws.ecr"]
    detail-type = ["ECR Image Scan"]
    detail = {
      repository-name = [aws_ecr_repository.this.name]
      finding-severity-counts = {
        CRITICAL = [{ exists = true }]
        HIGH     = [{ exists = true }]
      }
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "ecr_scan_sns" {
  count = var.alert_sns_topic_arn != "" ? 1 : 0
  rule  = aws_cloudwatch_event_rule.ecr_scan_findings.name
  arn   = var.alert_sns_topic_arn
}
