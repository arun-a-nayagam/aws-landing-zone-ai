variable "member_account_id" {
  description = "Workload account whose findings should flow to this (admin) account"
}

variable "member_email" {
  description = "Email of the workload account (GuardDuty's API asks for it)"
}

variable "member_detector_id" {
  description = "GuardDuty detector in the workload account (makes Terraform create it first)"
}
