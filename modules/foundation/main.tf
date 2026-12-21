# The permanent foundation, built once in the Management account and left in place.
# Everything here is free when nothing is running in the accounts.
#
#   Root
#   ├── Security   -> Log Archive account (central, locked-down log bucket)
#   │              -> Audit account (GuardDuty admin; the remediation pipeline runs here)
#   ├── Workloads  -> Dev account   (the "victim")
#   └── Suspended  -> empty; deny-all SCP. The AI moves a compromised account here.

# ---------------------------------------------------------------- the organization

resource "aws_organizations_organization" "this" {
  feature_set = "ALL" # needed for SCPs

  # Let these AWS services work across all accounts in the organization.
  aws_service_access_principals = [
    "cloudtrail.amazonaws.com", # organization-wide CloudTrail (see modules/org-trail)
    "guardduty.amazonaws.com",
    "malware-protection.guardduty.amazonaws.com",
    "sso.amazonaws.com", # IAM Identity Center (single sign-on); keep it on even if unused
  ]

  enabled_policy_types = ["SERVICE_CONTROL_POLICY"]

  lifecycle {
    prevent_destroy = true # see docs/02-terraform-new-bits.md
  }
}

locals {
  root_id = aws_organizations_organization.this.roots[0].id
}

resource "aws_organizations_organizational_unit" "ou" {
  for_each = toset(["Security", "Workloads", "Suspended"])

  name      = each.key
  parent_id = local.root_id
}

# ---------------------------------------------------------------- the accounts

# AWS creates each account with a role called OrganizationAccountAccessRole that the
# Management account can assume. That is how Terraform (and you) get into them:
# no extra users or passwords.
resource "aws_organizations_account" "this" {
  for_each = var.accounts

  name      = each.key
  email     = each.value.email
  parent_id = aws_organizations_organizational_unit.ou[each.value.ou].id
  role_name = "OrganizationAccountAccessRole"

  # Closing an account takes 90 days and AWS limits how many you can close,
  # so these accounts are kept, never destroyed.
  close_on_deletion = false

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [role_name, parent_id] # parent_id: the AI may move Dev to Suspended
  }
}

# ---------------------------------------------------------------- guardrails (SCPs)

# Suspended OU: deny everything to everyone, except the break-glass role you use
# from the Management account to investigate and to move the account back.
resource "aws_organizations_policy" "deny_all" {
  name        = "suspended-deny-all"
  description = "Quarantine: deny all actions except the break-glass admin role"

  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "DenyAllExceptBreakGlass"
      Effect   = "Deny"
      Action   = "*"
      Resource = "*"
      Condition = {
        ArnNotLike = { "aws:PrincipalArn" = "arn:aws:iam::*:role/OrganizationAccountAccessRole" }
      }
    }]
  })
}

resource "aws_organizations_policy_attachment" "suspended" {
  policy_id = aws_organizations_policy.deny_all.id
  target_id = aws_organizations_organizational_unit.ou["Suspended"].id
}

# Workloads OU: an attacker in Dev must not be able to switch off our detection,
# or take the account out of the organization.
resource "aws_organizations_policy" "protect_security" {
  name        = "workloads-protect-security"
  description = "Stop workload accounts disabling GuardDuty or leaving the organization"

  content = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "NoLeavingTheOrg"
        Effect   = "Deny"
        Action   = "organizations:LeaveOrganization"
        Resource = "*"
      },
      {
        Sid    = "NoTurningOffGuardDuty"
        Effect = "Deny"
        Action = [
          "guardduty:DeleteDetector",
          "guardduty:UpdateDetector",
          "guardduty:DisassociateFromAdministratorAccount",
          "guardduty:CreateIPSet",
          "guardduty:UpdateIPSet",
        ]
        Resource = "*"
        # Terraform (through this role) still needs to build and destroy the demo.
        Condition = {
          ArnNotLike = { "aws:PrincipalArn" = "arn:aws:iam::*:role/OrganizationAccountAccessRole" }
        }
      },
    ]
  })
}

resource "aws_organizations_policy_attachment" "workloads" {
  policy_id = aws_organizations_policy.protect_security.id
  target_id = aws_organizations_organizational_unit.ou["Workloads"].id
}

# ---------------------------------------------------------------- GuardDuty admin

# Make the Audit account GuardDuty's administrator, so findings from every account land there.
resource "aws_guardduty_organization_admin_account" "this" {
  admin_account_id = aws_organizations_account.this[var.security_tooling_account].id

  depends_on = [aws_organizations_organization.this]
}
