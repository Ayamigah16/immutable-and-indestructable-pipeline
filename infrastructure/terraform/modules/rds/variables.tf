variable "identifier" {
  description = "RDS instance identifier"
  type        = string
}

variable "db_name" {
  description = "Name of the initial database"
  type        = string
  default     = "fincorp"
}

variable "db_username" {
  description = "Master username"
  type        = string
  sensitive   = true
}

variable "db_password" {
  description = "Master password — use Secrets Manager in production"
  type        = string
  sensitive   = true
}

variable "instance_class" {
  description = "RDS instance type"
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Initial allocated storage in GiB"
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Maximum storage autoscaling ceiling in GiB"
  type        = number
  default     = 100
}

variable "multi_az" {
  description = "Enable Multi-AZ deployment for high availability"
  type        = bool
  default     = false
}

variable "vpc_id" {
  description = "VPC ID where the RDS instance will be placed"
  type        = string
}

variable "subnet_ids" {
  description = "List of subnet IDs for the DB subnet group (at least 2 AZs)"
  type        = list(string)
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to connect to port 5432"
  type        = list(string)
  default     = []
}

variable "kms_key_arn" {
  description = "KMS key ARN for storage encryption. Empty = AWS-managed key."
  type        = string
  default     = ""
}

variable "backup_retention_period" {
  description = "Automated backup retention in days (1–35). Required for AWS Backup."
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Enable deletion protection. Set to false for DR simulation."
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "Skip final snapshot on destroy. Set to true for DR simulation."
  type        = bool
  default     = false
}

variable "alert_sns_topic_arn" {
  description = "SNS topic ARN for CloudWatch alarm notifications. Empty = no alerts."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Resource tags"
  type        = map(string)
  default     = {}
}
