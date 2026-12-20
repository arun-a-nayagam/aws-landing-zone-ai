# AWS Config in the workload account: it records how resources are configured and
# checks them against rules. These are DETECTIVE guardrails: they don't block anything,
# they flag what is wrong. (SCPs are the PREVENTIVE guardrails; the AI pipeline is RESPONSIVE.)

data "aws_caller_identity" "current" {}

# The role AWS Config uses to read resource settings. AWS defines its permissions.
resource "aws_iam_service_linked_role" "config" {
  aws_service_name = "config.amazonaws.com"
}

resource "aws_config_configuration_recorder" "this" {
  name     = "default"
  role_arn = aws_iam_service_linked_role.config.arn

  # Record only the resource types the demo uses. Recording everything costs more.
  recording_group {
    all_supported = false
    resource_types = [
      "AWS::EC2::Instance",
      "AWS::EC2::SecurityGroup",
      "AWS::EC2::Volume",
      "AWS::EC2::NetworkAcl",
      "AWS::IAM::Role",
    ]
  }
}

# Where Config writes its history: the central bucket in Log Archive.
resource "aws_config_delivery_channel" "this" {
  name           = "default"
  s3_bucket_name = var.log_bucket_name

  depends_on = [aws_config_configuration_recorder.this]
}

resource "aws_config_configuration_recorder_status" "this" {
  name       = aws_config_configuration_recorder.this.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}

resource "aws_config_config_rule" "managed" {
  for_each = var.rules

  name = each.key
  source {
    owner             = "AWS"
    source_identifier = each.value
  }

  depends_on = [aws_config_configuration_recorder_status.this]
}
