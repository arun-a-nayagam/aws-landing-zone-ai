# A role in the Management account that can do exactly one thing:
# move the listed workload accounts from their normal OU into the Suspended OU.
# (Only the Management account can move accounts between OUs.)

data "aws_caller_identity" "current" {}
data "aws_organizations_organization" "this" {}

locals {
  mgmt   = data.aws_caller_identity.current.account_id
  org_id = data.aws_organizations_organization.this.id
}

resource "aws_iam_role" "org_mover" {
  name = "ai-remediation-org-mover"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.audit_account_id}:root" }
      Action    = "sts:AssumeRole"
      Condition = {
        ArnEquals = { "aws:PrincipalArn" = "arn:aws:iam::${var.audit_account_id}:role/${var.act_role_name}" }
      }
    }]
  })
}

resource "aws_iam_role_policy" "org_mover" {
  name = "move-to-suspended-only"
  role = aws_iam_role.org_mover.id

  # MoveAccount is checked against the account, where it comes FROM and where it goes TO.
  # Listing only these OUs and accounts means the role cannot move anything anywhere else.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "organizations:MoveAccount"
        Resource = concat(
          ["arn:aws:organizations::${local.mgmt}:ou/${local.org_id}/${var.workload_ou_id}"],
          ["arn:aws:organizations::${local.mgmt}:ou/${local.org_id}/${var.suspended_ou_id}"],
          [for a in var.workload_account_ids : "arn:aws:organizations::${local.mgmt}:account/${local.org_id}/${a}"],
        )
      },
      {
        Effect   = "Allow"
        Action   = "organizations:ListParents"
        Resource = "*"
      },
    ]
  })
}
