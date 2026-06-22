###############################################################################
# AWS Backup — Daily Snapshots + Cross-Region Copy (us-east-1 → us-west-2)
###############################################################################

terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 5.0"
      configuration_aliases = [aws.dr]
    }
  }
}

###############################################################################
# Primary Backup Vault — us-east-1
###############################################################################

resource "aws_backup_vault" "primary" {
  name        = var.primary_vault_name
  kms_key_arn = var.primary_kms_key_arn != "" ? var.primary_kms_key_arn : null

  tags = merge(var.tags, {
    Name   = var.primary_vault_name
    Region = "us-east-1"
    Role   = "primary"
  })
}

# Prevent accidental deletion of the vault (it holds our backups)
resource "aws_backup_vault_lock_configuration" "primary" {
  backup_vault_name   = aws_backup_vault.primary.name
  min_retention_days  = 7
  # max_retention_days omitted = no upper limit
  # changeable_for_days omitted = vault is locked immediately
}

###############################################################################
# DR Backup Vault — us-west-2
###############################################################################

resource "aws_backup_vault" "dr" {
  provider = aws.dr

  name        = var.dr_vault_name
  kms_key_arn = var.dr_kms_key_arn != "" ? var.dr_kms_key_arn : null

  tags = merge(var.tags, {
    Name   = var.dr_vault_name
    Region = "us-west-2"
    Role   = "dr"
  })
}

###############################################################################
# IAM Role for AWS Backup Service
###############################################################################

data "aws_iam_policy_document" "backup_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "fincorp-aws-backup-role"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
  tags               = var.tags
}

# AWS-managed policy — grants Backup permissions to create/restore snapshots
resource "aws_iam_role_policy_attachment" "backup_service" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

# Additional permissions for cross-region copy
resource "aws_iam_role_policy" "backup_cross_region" {
  name = "backup-cross-region-copy"
  role = aws_iam_role.backup.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCrossRegionCopy"
        Effect = "Allow"
        Action = [
          "backup:CopyIntoBackupVault",
          "backup:DescribeBackupVault",
        ]
        Resource = aws_backup_vault.dr.arn
      },
      {
        Sid    = "AllowKMSAccess"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey",
          "kms:DescribeKey",
          "kms:CreateGrant",
        ]
        Resource = "*"
      }
    ]
  })
}

###############################################################################
# Backup Plan — Daily schedule with cross-region copy rule
###############################################################################

resource "aws_backup_plan" "fincorp_daily" {
  name = "fincorp-daily-backup"

  rule {
    rule_name         = "daily-snapshot-with-cross-region-copy"
    target_vault_name = aws_backup_vault.primary.name
    schedule          = "cron(0 2 * * ? *)"  # Daily at 02:00 UTC
    start_window      = 60    # minutes — backup must start within 1h of schedule
    completion_window = 180   # minutes — backup must complete within 3h

    lifecycle {
      delete_after = 35  # keep daily snapshots for 35 days in primary vault
    }

    # Cross-Region copy rule — replicate every snapshot to us-west-2 DR vault
    copy_action {
      destination_vault_arn = aws_backup_vault.dr.arn

      lifecycle {
        delete_after = 35  # keep copies for 35 days in DR vault
      }
    }

    recovery_point_tags = merge(var.tags, {
      BackupType = "daily"
      CopiedTo   = var.dr_region
    })
  }

  # Weekly backup for longer retention (keep 12 weeks)
  rule {
    rule_name         = "weekly-snapshot"
    target_vault_name = aws_backup_vault.primary.name
    schedule          = "cron(0 3 ? * SUN *)"  # Sundays at 03:00 UTC
    start_window      = 60
    completion_window = 240

    lifecycle {
      delete_after = 84  # 12 weeks
    }

    recovery_point_tags = merge(var.tags, {
      BackupType = "weekly"
    })
  }

  tags = merge(var.tags, { Name = "fincorp-daily-backup" })
}

###############################################################################
# Backup Selection — tag-based selection of resources to backup
###############################################################################

resource "aws_backup_selection" "rds" {
  name         = "fincorp-rds-selection"
  plan_id      = aws_backup_plan.fincorp_daily.id
  iam_role_arn = aws_iam_role.backup.arn

  # Target specific RDS instance ARN passed in as variable
  resources = [var.rds_arn]
}

###############################################################################
# CloudWatch Alarms — alert on backup job failures
###############################################################################

resource "aws_cloudwatch_metric_alarm" "backup_job_failed" {
  alarm_name          = "fincorp-backup-job-failed"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "NumberOfBackupJobsFailed"
  namespace           = "AWS/Backup"
  period              = 86400  # 24 hours
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "AWS Backup job failure — investigate immediately"
  alarm_actions       = var.alert_sns_topic_arn != "" ? [var.alert_sns_topic_arn] : []
  treat_missing_data  = "notBreaching"

  dimensions = {
    BackupVaultName = aws_backup_vault.primary.name
  }

  tags = var.tags
}
