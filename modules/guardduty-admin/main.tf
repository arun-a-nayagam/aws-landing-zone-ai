# Make the Audit account GuardDuty's administrator, so findings from every account land there.
# Called from the Management account (only it can choose the delegated admin).
#
# Side effect: AWS automatically turns GuardDuty ON in the Audit account when it becomes
# admin. Terraform did not create that detector, so destroy would leave it running, and
# GuardDuty starts charging after its 30-day free trial. The terraform_data below turns it
# off on destroy.

resource "terraform_data" "turn_off_audit_guardduty_on_destroy" {
  input = {
    profile = var.audit_cli_profile
    region  = var.region
  }

  # AWS refuses to delete the admin's detector while it is still the admin. Terraform
  # destroys in reverse order of dependencies, and the admin resource below depends on
  # this one, so the admin is removed first and this command runs after it.
  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      for d in $(aws guardduty list-detectors --profile ${self.input.profile} --region ${self.input.region} --query 'DetectorIds' --output text); do
        echo "Turning off GuardDuty in Audit (detector $d)"
        aws guardduty delete-detector --profile ${self.input.profile} --region ${self.input.region} --detector-id $d
      done
    EOT
  }
}

resource "aws_guardduty_organization_admin_account" "this" {
  admin_account_id = var.admin_account_id

  depends_on = [terraform_data.turn_off_audit_guardduty_on_destroy]
}
