output "ecr_repository_url" {
  description = "ECR repository URL — set as ECR_REPOSITORY in GitHub Actions"
  value       = module.ecr.repository_url
}

output "ecr_repository_arn" {
  value = module.ecr.repository_arn
}

output "codeartifact_domain" {
  description = "CodeArtifact domain name"
  value       = module.codeartifact.domain_name
}

output "codeartifact_domain_owner" {
  description = "CodeArtifact domain owner (AWS account ID)"
  value       = module.codeartifact.domain_owner
}

output "codeartifact_npm_repo" {
  description = "npm repository name — set as CODEARTIFACT_NPM_REPO in GitHub Actions"
  value       = module.codeartifact.npm_repository_name
}

output "codeartifact_pip_repo" {
  description = "pip repository name — set as CODEARTIFACT_PIP_REPO in GitHub Actions"
  value       = module.codeartifact.pip_repository_name
}

output "cicd_role_arn" {
  description = "GitHub Actions OIDC role ARN — set as AWS_CICD_ROLE_ARN in GitHub Secrets"
  value       = aws_iam_role.github_actions_cicd.arn
}

output "rds_endpoint" {
  description = "Primary RDS endpoint (us-east-1)"
  value       = module.rds.db_endpoint
}

output "rds_instance_arn" {
  description = "Primary RDS instance ARN (used for backup selection)"
  value       = module.rds.db_instance_arn
}

output "backup_vault_name" {
  description = "Primary backup vault name (us-east-1)"
  value       = module.backup.primary_vault_name
}

output "dr_vault_name" {
  description = "DR backup vault name (us-west-2)"
  value       = module.backup.dr_vault_name
}
