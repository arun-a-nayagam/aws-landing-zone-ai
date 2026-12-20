output "instance_id" { value = aws_instance.victim.id }
output "quarantine_security_group_id" { value = aws_security_group.quarantine.id }
output "executor_role_arn" { value = aws_iam_role.executor.arn }
output "guardduty_detector_id" { value = aws_guardduty_detector.this.id }
