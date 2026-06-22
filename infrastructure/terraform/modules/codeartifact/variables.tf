variable "domain_name" {
  description = "CodeArtifact domain name (e.g. fincorp)"
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of KMS key for CodeArtifact domain encryption. Empty = AWS-managed."
  type        = string
  default     = ""
}

variable "cicd_role_arns" {
  description = "List of IAM role ARNs allowed to authenticate and read from CodeArtifact"
  type        = list(string)
}

variable "tags" {
  description = "Resource tags"
  type        = map(string)
  default     = {}
}
