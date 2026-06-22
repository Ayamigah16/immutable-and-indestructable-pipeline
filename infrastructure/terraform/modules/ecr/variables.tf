variable "repository_name" {
  description = "Name of the ECR repository"
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of KMS key for ECR encryption. Leave empty to use AWS-managed key."
  type        = string
  default     = ""
}

variable "cicd_role_arns" {
  description = "List of IAM role ARNs that can push/pull images (CI/CD runners)"
  type        = list(string)
}

variable "alert_sns_topic_arn" {
  description = "SNS topic ARN for CVE scan alerts. Leave empty to skip."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Resource tags"
  type        = map(string)
  default     = {}
}
