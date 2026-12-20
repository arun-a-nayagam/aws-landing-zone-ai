variable "log_bucket_name" {
  description = "Central log bucket in the Log Archive account (Config snapshots go here)"
}

variable "rules" {
  description = "AWS managed Config rules to turn on: our name => AWS rule identifier"
  type        = map(string)
  default = {
    "ec2-imdsv2-required"   = "EC2_IMDSV2_CHECK"
    "no-open-ssh"           = "INCOMING_SSH_DISABLED"
    "ebs-volumes-encrypted" = "ENCRYPTED_VOLUMES"
  }
}
