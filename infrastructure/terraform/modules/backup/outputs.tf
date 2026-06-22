output "primary_vault_name" {
  description = "Primary backup vault name (us-east-1)"
  value       = aws_backup_vault.primary.name
}

output "primary_vault_arn" {
  description = "Primary backup vault ARN"
  value       = aws_backup_vault.primary.arn
}

output "dr_vault_name" {
  description = "DR backup vault name (us-west-2)"
  value       = aws_backup_vault.dr.name
}

output "dr_vault_arn" {
  description = "DR backup vault ARN (us-west-2)"
  value       = aws_backup_vault.dr.arn
}

output "backup_plan_id" {
  description = "AWS Backup plan ID"
  value       = aws_backup_plan.fincorp_daily.id
}

output "backup_plan_arn" {
  description = "AWS Backup plan ARN"
  value       = aws_backup_plan.fincorp_daily.arn
}

output "backup_role_arn" {
  description = "IAM role ARN used by AWS Backup"
  value       = aws_iam_role.backup.arn
}
