variable "name" {
  description = "Name prefix for everything this module creates"
  default     = "ai-remediation"
}

variable "region" {
  description = "AWS region, e.g. eu-west-2"
}

variable "model_id" {
  description = "Bedrock model or inference profile id for Claude"
  default     = "eu.anthropic.claude-sonnet-4-6"
}

variable "subnet_ids" {
  description = "Private subnets for the decide Lambda (from the network deployment)"
  type        = list(string)
}

variable "lambda_security_group_id" {
  description = "Security group for the decide Lambda (from the network deployment)"
}

variable "allowed_account_ids" {
  description = "Workload accounts the pipeline may change. Never put Management, Audit or Log Archive here."
  type        = list(string)
}

variable "org_mover_role_arn" {
  description = "Role in the Management account that can move an account to the Suspended OU"
}

variable "suspended_ou_id" {
  description = "Id of the Suspended OU"
}

variable "allow_suspend" {
  description = "Master switch for the suspend_account playbook"
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email address that receives the after-the-fact alerts"
}

variable "min_severity" {
  description = "Only GuardDuty findings at or above this severity start the workflow (4 = Medium, 7 = High)"
  default     = 4
}
