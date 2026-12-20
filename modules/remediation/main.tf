# The remediation pipeline, in the Audit account (GuardDuty's delegated admin,
# so findings from EVERY account arrive here):
#
#   GuardDuty finding -> EventBridge rule -> Step Functions:
#        Decide (Lambda + Claude) -> Act (Lambda) -> Record (DynamoDB) -> Notify (SNS email)

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  # Inference profiles like "eu.anthropic..." route to several EU regions, so the
  # policy must allow the profile itself AND the model in any region it routes to.
  base_model_id = replace(var.model_id, "/^(eu|us|global|apac|au|jp)\\./", "")
}

# ---------------------------------------------------------------- audit log + alerts

# One row per finding handled: what was found, what Claude decided, what was done, how fast.
resource "aws_dynamodb_table" "decisions" {
  name         = "${var.name}-decisions"
  billing_mode = "PAY_PER_REQUEST" # no fixed cost, pay per write
  hash_key     = "finding_id"
  range_key    = "contained_at"

  attribute {
    name = "finding_id"
    type = "S"
  }

  attribute {
    name = "contained_at"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_sns_topic" "alerts" {
  name = "${var.name}-alerts"
}

# AWS emails a "Confirm subscription" link. Alerts only arrive after you click it.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------------------------------------------------------- Lambda code

# Zip the lambdas/ folder. Both functions share one zip, each with its own handler.
data "archive_file" "lambdas" {
  type        = "zip"
  source_dir  = "${path.module}/../../lambdas"
  output_path = "${path.module}/.build/lambdas.zip"
  excludes    = ["__pycache__"]
}

# ---------------------------------------------------------------- decide Lambda (talks to Claude)

resource "aws_iam_role" "decide" {
  name = "${var.name}-decide"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Logs + permission to create network interfaces in our private subnets.
resource "aws_iam_role_policy_attachment" "decide_vpc" {
  role       = aws_iam_role.decide.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "decide_bedrock" {
  name = "invoke-claude"
  role = aws_iam_role.decide.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "bedrock:InvokeModel" # the Converse API uses this permission
      Resource = [
        "arn:aws:bedrock:${var.region}:${local.account_id}:inference-profile/${var.model_id}",
        "arn:aws:bedrock:*::foundation-model/${local.base_model_id}",
      ]
    }]
  })
}

resource "aws_cloudwatch_log_group" "decide" {
  name              = "/aws/lambda/${var.name}-decide"
  retention_in_days = 30
}

resource "aws_lambda_function" "decide" {
  function_name    = "${var.name}-decide"
  role             = aws_iam_role.decide.arn
  runtime          = "python3.13"
  handler          = "decide.handler"
  filename         = data.archive_file.lambdas.output_path
  source_code_hash = data.archive_file.lambdas.output_base64sha256 # redeploy when the code changes
  timeout          = 60
  memory_size      = 256

  # Runs inside the private VPC: its only route out is the Bedrock endpoint.
  vpc_config {
    subnet_ids         = var.subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      MODEL_ID = var.model_id
    }
  }

  depends_on = [aws_cloudwatch_log_group.decide]
}

# ---------------------------------------------------------------- act Lambda (makes the changes)

resource "aws_iam_role" "act" {
  name = "${var.name}-act" # the target and org-mover roles trust this exact name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "act_logs" {
  role       = aws_iam_role.act.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# The act Lambda can do NOTHING itself except step into the two narrow roles.
resource "aws_iam_role_policy" "act_assume" {
  name = "assume-executor-roles"
  role = aws_iam_role.act.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Resource = concat(
        [for a in var.allowed_account_ids : "arn:aws:iam::${a}:role/ai-remediation-executor"],
        [var.org_mover_role_arn],
      )
    }]
  })
}

resource "aws_cloudwatch_log_group" "act" {
  name              = "/aws/lambda/${var.name}-act"
  retention_in_days = 30
}

# Not in the VPC: the Organizations API (for suspend_account) has no endpoint in
# eu-west-2, and everything this Lambda does goes through other accounts' roles anyway.
resource "aws_lambda_function" "act" {
  function_name    = "${var.name}-act"
  role             = aws_iam_role.act.arn
  runtime          = "python3.13"
  handler          = "act.handler"
  filename         = data.archive_file.lambdas.output_path
  source_code_hash = data.archive_file.lambdas.output_base64sha256
  timeout          = 60
  memory_size      = 256

  environment {
    variables = {
      ALLOWED_ACCOUNT_IDS = join(",", var.allowed_account_ids)
      ORG_MOVER_ROLE_ARN  = var.org_mover_role_arn
      SUSPENDED_OU_ID     = var.suspended_ou_id
      ALLOW_SUSPEND       = tostring(var.allow_suspend)
    }
  }

  depends_on = [aws_cloudwatch_log_group.act]
}

# ---------------------------------------------------------------- Step Functions workflow

resource "aws_iam_role" "workflow" {
  name = "${var.name}-workflow"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "states.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "workflow" {
  name = "run-steps"
  role = aws_iam_role.workflow.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "lambda:InvokeFunction", Resource = [aws_lambda_function.decide.arn, aws_lambda_function.act.arn] },
      { Effect = "Allow", Action = "dynamodb:PutItem", Resource = aws_dynamodb_table.decisions.arn },
      { Effect = "Allow", Action = "sns:Publish", Resource = aws_sns_topic.alerts.arn },
    ]
  })
}

resource "aws_sfn_state_machine" "this" {
  name     = var.name
  role_arn = aws_iam_role.workflow.arn

  # The workflow definition lives in its own file so you can read it as a picture of the flow.
  definition = templatefile("${path.module}/workflow.asl.json", {
    decide_arn = aws_lambda_function.decide.arn
    act_arn    = aws_lambda_function.act.arn
    table_name = aws_dynamodb_table.decisions.name
    topic_arn  = aws_sns_topic.alerts.arn
  })
}

# ---------------------------------------------------------------- EventBridge: the trigger

resource "aws_cloudwatch_event_rule" "guardduty" {
  name        = "${var.name}-guardduty-findings"
  description = "GuardDuty findings at or above the minimum severity"

  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
    detail = {
      severity = [{ numeric = [">=", var.min_severity] }]
    }
  })
}

resource "aws_iam_role" "events" {
  name = "${var.name}-events"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "events" {
  name = "start-workflow"
  role = aws_iam_role.events.id

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "states:StartExecution", Resource = aws_sfn_state_machine.this.arn }]
  })
}

resource "aws_cloudwatch_event_target" "workflow" {
  rule     = aws_cloudwatch_event_rule.guardduty.name
  arn      = aws_sfn_state_machine.this.arn
  role_arn = aws_iam_role.events.arn
}
