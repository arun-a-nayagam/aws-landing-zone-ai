variable "audit_account_id" {
  description = "Account where the remediation pipeline runs"
}

variable "act_role_name" {
  description = "Name of the act Lambda's role in the Audit account"
  default     = "ai-remediation-act"
}

variable "suspended_ou_id" {
  description = "Id of the Suspended OU (ou-xxxx-xxxxxxxx)"
}

variable "workload_ou_id" {
  description = "Id of the OU the workload account normally lives in"
}

variable "workload_account_ids" {
  description = "Accounts the pipeline is allowed to move to the Suspended OU"
  type        = list(string)
}
