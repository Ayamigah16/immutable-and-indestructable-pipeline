output "domain_name" {
  description = "CodeArtifact domain name"
  value       = aws_codeartifact_domain.this.domain
}

output "domain_owner" {
  description = "AWS account ID that owns the domain"
  value       = aws_codeartifact_domain.this.owner
}

output "npm_repository_name" {
  description = "Internal npm repository name"
  value       = aws_codeartifact_repository.npm.repository
}

output "pip_repository_name" {
  description = "Internal pip repository name"
  value       = aws_codeartifact_repository.pip.repository
}

output "npm_repository_endpoint" {
  description = "npm repository endpoint URL (use as npm registry)"
  value       = aws_codeartifact_repository.npm.repository_endpoint
  sensitive   = false
}

output "pip_repository_endpoint" {
  description = "pip repository endpoint URL (use as pip index-url)"
  value       = aws_codeartifact_repository.pip.repository_endpoint
  sensitive   = false
}
