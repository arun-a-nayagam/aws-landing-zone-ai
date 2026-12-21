# LAYER 1b: baseline (after the foundation). Cheap; keep it while you use the demo.
#   - central log bucket in Log Archive + organization-wide CloudTrail
#   - GuardDuty administrator (Audit)
#   - the same safe defaults in every member account
# terraform destroy removes all of it, logs included, so nothing is left that costs money.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    key          = "dev/baseline/terraform.tfstate"
    use_lockfile = true
  }
}

data "terraform_remote_state" "foundation" {
  backend = "s3"
  config = {
    bucket  = var.state_bucket
    key     = "dev/foundation/terraform.tfstate"
    region  = var.region
    profile = var.aws_profile
  }
}

locals {
  foundation = data.terraform_remote_state.foundation.outputs.foundation_module_outputs
  accounts   = local.foundation.account_ids
}

# One provider per account (see docs/02-terraform-new-bits.md).
provider "aws" {
  alias   = "management"
  region  = var.region
  profile = var.aws_profile
}

provider "aws" {
  alias   = "log_archive"
  region  = var.region
  profile = var.aws_profile
  assume_role {
    role_arn = "arn:aws:iam::${local.accounts["LogArchive"]}:role/OrganizationAccountAccessRole"
  }
}

provider "aws" {
  alias   = "audit"
  region  = var.region
  profile = var.aws_profile
  assume_role {
    role_arn = "arn:aws:iam::${local.accounts["Audit"]}:role/OrganizationAccountAccessRole"
  }
}

provider "aws" {
  alias   = "dev"
  region  = var.region
  profile = var.aws_profile
  assume_role {
    role_arn = "arn:aws:iam::${local.accounts["Dev"]}:role/OrganizationAccountAccessRole"
  }
}

# ---------------------------------------------------------------- central logging

module "log_archive" {
  source    = "../../../modules/log-archive"
  providers = { aws = aws.log_archive }

  bucket_name           = var.log_bucket_name
  org_id                = local.foundation.org_id
  management_account_id = local.foundation.management_account_id
  config_account_ids    = [local.accounts["Dev"]]
}

module "org_trail" {
  source    = "../../../modules/org-trail"
  providers = { aws = aws.management }

  bucket_name = module.log_archive.bucket_name
}

# ---------------------------------------------------------------- GuardDuty administrator

# Audit becomes GuardDuty's admin for the organization. Kept here (not in the foundation)
# so that destroying the baseline also turns GuardDuty off and leaves nothing that costs money.
module "guardduty_admin" {
  source    = "../../../modules/guardduty-admin"
  providers = { aws = aws.management }

  admin_account_id  = local.accounts["Audit"]
  region            = var.region
  audit_cli_profile = var.audit_cli_profile # only used by destroy (see modules/guardduty-admin)
}

# ---------------------------------------------------------------- the same defaults in every member account
# A module can't loop over providers, so it is called once per account.

module "baseline_log_archive" {
  source    = "../../../modules/account-baseline"
  providers = { aws = aws.log_archive }
}

module "baseline_audit" {
  source    = "../../../modules/account-baseline"
  providers = { aws = aws.audit }
}

module "baseline_dev" {
  source    = "../../../modules/account-baseline"
  providers = { aws = aws.dev }
}

output "baseline_outputs" {
  value = {
    log_bucket_name = module.log_archive.bucket_name
    trail_arn       = module.org_trail.trail_arn
  }
}
