variable "region" {
  default = "eu-west-2"
}

variable "aws_profile" {
  description = "AWS CLI profile for the Management account (Terraform reaches the other accounts from it)"
}

variable "state_bucket" {
  description = "The S3 bucket holding Terraform state (same as in backend.hcl)"
}

variable "alert_email" {
  description = "Where the after-the-fact alerts are emailed"
}

variable "model_id" {
  description = "Claude on Bedrock. The eu. profile keeps requests inside EU regions."
  default     = "eu.anthropic.claude-sonnet-4-6"
}

variable "allow_suspend" {
  description = "Let the AI move the Dev account into the Suspended OU"
  type        = bool
  default     = false
}

variable "audit_cli_profile" {
  description = "AWS CLI profile for the Audit account (from demo/aws-config.example). Used on destroy to unlink Dev from GuardDuty"
  default     = "demo-audit"
}

variable "dev_cli_profile" {
  description = "AWS CLI profile for the Dev account (from demo/aws-config.example). Used on destroy to delete evidence snapshots"
  default     = "demo-dev"
}
