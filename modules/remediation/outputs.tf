output "state_machine_arn" { value = aws_sfn_state_machine.this.arn }
output "decisions_table" { value = aws_dynamodb_table.decisions.name }
output "alerts_topic_arn" { value = aws_sns_topic.alerts.arn }
