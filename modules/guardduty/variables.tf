variable "member_account_id" {
  description = "Workload account whose findings should flow to this (admin) account"
}

variable "member_email" {
  description = "Email of the workload account (GuardDuty's API asks for it)"
}

variable "member_detector_id" {
  description = "GuardDuty detector in the workload account (makes Terraform create it first)"
}

variable "region" {
  description = "Region of the GuardDuty detector"
}

variable "cli_profile" {
  description = "AWS CLI profile for the Audit account, used only on destroy to unlink the member"
  default     = "demo-audit"
}
