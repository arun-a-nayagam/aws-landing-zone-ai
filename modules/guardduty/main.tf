# Link the Dev account to GuardDuty in the Audit account,
# so Dev's findings show up (and fire EventBridge events) in Audit.

# Audit's own detector is NOT created here. AWS switches GuardDuty on in the Audit account by
# itself when the foundation makes Audit the delegated administrator, and refuses to delete it
# while Audit holds that role. So it belongs to the permanent foundation, and we only look it up.
data "aws_guardduty_detector" "audit" {}

resource "aws_guardduty_member" "dev" {
  detector_id = data.aws_guardduty_detector.audit.id
  account_id  = var.member_account_id
  email       = var.member_email
  invite      = false # organization members don't need an invitation

  depends_on = [var.member_detector_id]

  # AWS doesn't return email or invite for organization members, so Terraform would
  # otherwise see a difference on every plan and replace (unlink + relink) the member.
  lifecycle {
    ignore_changes = [email, invite]
  }
}
