# LAYER 2: the on-demand demo. "terraform apply" when you need it, "terraform destroy" afterwards.
# One apply builds pieces in THREE accounts, using one login (your Management profile).

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  backend "s3" {
    key          = "dev/demo/terraform.tfstate"
    use_lockfile = true
  }
}

# Account ids and OU ids come from the foundation's state (one stack reading another's outputs).
data "terraform_remote_state" "foundation" {
  backend = "s3"
  config = {
    bucket  = var.state_bucket
    key     = "dev/foundation/terraform.tfstate"
    region  = var.region
    profile = var.aws_profile
  }
}

data "terraform_remote_state" "baseline" {
  backend = "s3"
  config = {
    bucket  = var.state_bucket
    key     = "dev/baseline/terraform.tfstate"
    region  = var.region
    profile = var.aws_profile
  }
}

locals {
  foundation = data.terraform_remote_state.foundation.outputs.foundation_module_outputs
  baseline   = data.terraform_remote_state.baseline.outputs.baseline_outputs
  audit_id   = local.foundation.account_ids["Audit"]
  dev_id     = local.foundation.account_ids["Dev"]
}

# ---------------------------------------------------------------- three providers, one per account
# "alias" gives each provider block a name. A module is then told which one to use
# with  providers = { aws = aws.audit }. See docs/02-terraform-new-bits.md.

provider "aws" {
  alias   = "management"
  region  = var.region
  profile = var.aws_profile
}

provider "aws" {
  alias   = "audit"
  region  = var.region
  profile = var.aws_profile
  assume_role {
    role_arn = "arn:aws:iam::${local.audit_id}:role/OrganizationAccountAccessRole"
  }
}

provider "aws" {
  alias   = "dev"
  region  = var.region
  profile = var.aws_profile
  assume_role {
    role_arn = "arn:aws:iam::${local.dev_id}:role/OrganizationAccountAccessRole"
  }
}

# ---------------------------------------------------------------- Dev account: the victim

module "target" {
  source    = "../../../modules/target"
  providers = { aws = aws.dev }

  name              = "ai-remediation-demo"
  vpc_cidr          = "10.30.0.0/24"
  subnet_cidr       = "10.30.0.0/26"
  availability_zone = "${var.region}a"
  audit_account_id  = local.audit_id
  cli_profile       = var.dev_cli_profile # only used by destroy (deletes evidence snapshots)
}

# Detective guardrails in Dev: AWS Config rules, history saved to the Log Archive bucket.
module "config_rules" {
  source    = "../../../modules/config-rules"
  providers = { aws = aws.dev }

  log_bucket_name = local.baseline.log_bucket_name
}

# ---------------------------------------------------------------- Audit account: detection + response

module "guardduty" {
  source    = "../../../modules/guardduty"
  providers = { aws = aws.audit }

  member_account_id  = local.dev_id
  member_email       = local.foundation.account_emails["Dev"]
  member_detector_id = module.target.guardduty_detector_id
  region             = var.region
  cli_profile        = var.audit_cli_profile # only used by destroy (see modules/guardduty)
}

module "network" {
  source    = "../../../modules/network"
  providers = { aws = aws.audit }

  name     = "ai-remediation"
  region   = var.region
  vpc_cidr = "10.20.0.0/24"
  subnets = {
    "${var.region}a" = "10.20.0.0/26"
    "${var.region}b" = "10.20.0.64/26"
  }
}

module "remediation" {
  source    = "../../../modules/remediation"
  providers = { aws = aws.audit }

  region                   = var.region
  model_id                 = var.model_id
  subnet_ids               = module.network.subnet_ids
  lambda_security_group_id = module.network.lambda_security_group_id
  allowed_account_ids      = [local.dev_id]
  org_mover_role_arn       = module.org_mover.role_arn
  suspended_ou_id          = local.foundation.ou_ids["Suspended"]
  allow_suspend            = var.allow_suspend
  alert_email              = var.alert_email
}

# ---------------------------------------------------------------- Management account: the OU mover

module "org_mover" {
  source    = "../../../modules/org-mover"
  providers = { aws = aws.management }

  audit_account_id     = local.audit_id
  suspended_ou_id      = local.foundation.ou_ids["Suspended"]
  workload_ou_id       = local.foundation.ou_ids["Workloads"]
  workload_account_ids = [local.dev_id]
}

# ---------------------------------------------------------------- outputs used by the demo scripts

output "demo" {
  value = {
    dev_account_id    = local.dev_id
    audit_account_id  = local.audit_id
    instance_id       = module.target.instance_id
    state_machine_arn = module.remediation.state_machine_arn
    decisions_table   = module.remediation.decisions_table
  }
}
