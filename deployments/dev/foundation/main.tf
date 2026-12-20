# LAYER 1: the permanent foundation (Organization, OUs, SCPs, accounts).
# Build once. Do not destroy (the accounts are protected with prevent_destroy).

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Bucket, region and profile come from ../../backend.hcl:
  #   terraform init -backend-config=../../backend.hcl
  backend "s3" {
    key          = "dev/foundation/terraform.tfstate"
    use_lockfile = true
  }
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile # Management account
}

module "foundation" {
  source = "../../../modules/foundation"

  accounts = {
    LogArchive = { email = var.log_archive_email, ou = "Security" }
    Audit      = { email = var.audit_email, ou = "Security" }
    Dev        = { email = var.dev_email, ou = "Workloads" }
  }
}

output "foundation_module_outputs" {
  value     = module.foundation
  sensitive = true # contains the account emails; view with: terraform output -json
}
