variable "primary_vault_name" {
  description = "Name of the backup vault in the primary region (us-east-1)"
  type        = string
  default     = "fincorp-primary-vault"
}

variable "dr_vault_name" {
  description = "Name of the backup vault in the DR region (us-west-2)"
  type        = string
  default     = "fincorp-dr-vault"
}

variable "dr_region" {
  description = "DR AWS region where backup copies will be stored"
  type        = string
  default     = "us-west-2"
}

variable "rds_arn" {
  description = "ARN of the RDS instance to include in the backup plan"
  type        = string
}

variable "primary_kms_key_arn" {
  description = "KMS key ARN for the primary vault. Empty = AWS-managed."
  type        = string
  default     = ""
}

variable "dr_kms_key_arn" {
  description = "KMS key ARN for the DR vault (in us-west-2). Empty = AWS-managed."
  type        = string
  default     = ""
}

variable "alert_sns_topic_arn" {
  description = "SNS topic ARN for backup failure alerts. Empty = no alerts."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Resource tags applied to all backup resources"
  type        = map(string)
  default     = {}
}
