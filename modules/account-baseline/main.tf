# The same few safe defaults, applied to every member account.
# (LZA calls these out in security-config.yaml / global-config.yaml; Control Tower
# has similar "controls".) All of them are free.

# Every new EBS volume and snapshot is encrypted, even if someone forgets to ask.
resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}

# No S3 bucket in this account can ever be made public by accident.
resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# If anyone ever creates IAM users with passwords, they must be strong.
resource "aws_iam_account_password_policy" "this" {
  minimum_password_length        = var.minimum_password_length
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  password_reuse_prevention      = 24
  max_password_age               = 90
  allow_users_to_change_password = true
}

# Finds anything (S3 buckets, roles, keys...) that is shared outside the account.
resource "aws_accessanalyzer_analyzer" "this" {
  analyzer_name = "account-analyzer"
  type          = "ACCOUNT"
}
