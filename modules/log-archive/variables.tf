variable "bucket_name" {
  description = "Globally unique name for the central log bucket"
}

variable "org_id" {
  description = "AWS Organization id (o-xxxxxxxxxx)"
}

variable "management_account_id" {
  description = "Account that owns the organization CloudTrail"
}

variable "trail_name" {
  description = "Name of the organization trail allowed to write here"
  default     = "org-trail"
}

variable "config_account_ids" {
  description = "Accounts whose AWS Config may deliver snapshots here"
  type        = list(string)
}

variable "retention_days" {
  description = "Delete logs after this many days (keeps the demo cheap; production keeps years)"
  default     = 90
}
