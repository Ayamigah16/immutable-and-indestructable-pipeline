variable "primary_region" {
  description = "Primary AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "Disaster Recovery region for backup copies"
  type        = string
  default     = "us-west-2"
}

variable "environment" {
  description = "Deployment environment name"
  type        = string
  default     = "prod"
}

variable "github_repo" {
  description = "GitHub repo in 'owner/repo' format for OIDC trust policy"
  type        = string
  # e.g. "Ayamigah16/immutable-and-indestructable-pipeline"
}

variable "db_name" {
  description = "RDS database name"
  type        = string
  default     = "fincorp"
}

variable "db_username" {
  description = "RDS master username"
  type        = string
  sensitive   = true
}

variable "db_password" {
  description = "RDS master password — use Secrets Manager in production"
  type        = string
  sensitive   = true
}

variable "primary_vpc_id" {
  description = "VPC ID in us-east-1 for the RDS subnet group"
  type        = string
}

variable "primary_subnet_ids" {
  description = "List of private subnet IDs in us-east-1 for RDS"
  type        = list(string)
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to connect to RDS (e.g. app subnet CIDRs)"
  type        = list(string)
  default     = []
}
