# The workload (Dev) account side of the demo:
#   1. a tiny VPC with one "victim" EC2 instance that we will make look compromised
#   2. an empty "ai-quarantine" security group, ready to isolate it
#   3. the executor role that the act Lambda (in Audit) assumes to make changes here

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# Latest Amazon Linux 2023 image, looked up from AWS's public parameter (no hard-coded AMI id).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ---------------------------------------------------------------- network

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = true # outbound internet so SSM Session Manager works; nothing is allowed in

  tags = { Name = "${var.name}-public" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Our own network ACL (instead of the default one) so the block_ip playbook has a clean place to add deny rules.
resource "aws_network_acl" "this" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = [aws_subnet.public.id]

  ingress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    from_port  = 0
    to_port    = 0
    cidr_block = "0.0.0.0/0"
  }

  egress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    from_port  = 0
    to_port    = 0
    cidr_block = "0.0.0.0/0"
  }

  tags = { Name = var.name }
}

# Normal security group: no inbound at all, any outbound.
resource "aws_security_group" "web" {
  name        = "${var.name}-web"
  description = "Demo instance: no inbound, all outbound"
  vpc_id      = aws_vpc.this.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Quarantine security group: no rules at all. When Terraform creates a security group
# with no egress block it removes AWS's default "allow all outbound" rule, so this
# group blocks everything in both directions.
resource "aws_security_group" "quarantine" {
  name        = "ai-quarantine"
  description = "Isolation: no inbound or outbound traffic"
  vpc_id      = aws_vpc.this.id
}

# ---------------------------------------------------------------- the victim instance

resource "aws_iam_role" "instance" {
  name = "${var.name}-instance"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Lets you open a shell with Session Manager (no SSH keys, no open ports) and run the trigger command.
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "instance" {
  name = "${var.name}-instance"
  role = aws_iam_role.instance.name
}

resource "aws_instance" "victim" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = aws_iam_instance_profile.instance.name

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  tags = { Name = "${var.name}-victim" }

  # The act Lambda changes this instance's security groups during the demo.
  # Tell Terraform not to "fix" that back on the next apply.
  lifecycle {
    ignore_changes = [vpc_security_group_ids, tags]
  }
}

# ---------------------------------------------------------------- executor role

# Trust: only the act Lambda's role in the Audit account may assume this role.
# We trust the Audit account and then narrow it with aws:PrincipalArn. That way this
# role can be created BEFORE the Lambda role exists (no chicken-and-egg).
resource "aws_iam_role" "executor" {
  name = var.executor_role_name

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

# Only what the playbooks need. Notice there is nothing that deletes or terminates.
resource "aws_iam_role_policy" "executor" {
  name = "playbooks"
  role = aws_iam_role.executor.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Look"
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeNetworkAcls",
          "iam:GetInstanceProfile",
        ]
        Resource = "*"
      },
      {
        Sid    = "Contain"
        Effect = "Allow"
        Action = [
          "ec2:ModifyNetworkInterfaceAttribute", # quarantine_instance
          "ec2:CreateSnapshot",                  # snapshot_volumes
          "ec2:CreateTags",
          "ec2:CreateNetworkAclEntry", # block_ip
        ]
        Resource = "*"
      },
      {
        Sid      = "RevokeSessions"
        Effect   = "Allow"
        Action   = "iam:PutRolePolicy" # revoke_role_sessions
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/*"
      },
      {
        # Never let the pipeline touch the break-glass admin role or its own role.
        Sid    = "ProtectAdminRoles"
        Effect = "Deny"
        Action = "iam:*"
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/OrganizationAccountAccessRole",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.executor_role_name}",
        ]
      },
    ]
  })
}

# ---------------------------------------------------------------- GuardDuty in this account

# Its findings are forwarded to the Audit account (see modules/guardduty).
resource "aws_guardduty_detector" "this" {
  enable = true
}

# ---------------------------------------------------------------- clean-up on destroy

# The act Lambda takes evidence snapshots at run time, so Terraform never created them
# and would leave them behind (a few pence a month each). This deletes them on destroy,
# so a torn-down demo costs nothing. A real system would KEEP evidence for its retention
# period, in a separate forensics account.
# Same pattern as modules/guardduty: a destroy-time command, values read from self.input.
resource "terraform_data" "delete_evidence_snapshots_on_destroy" {
  input = {
    profile = var.cli_profile
    region  = data.aws_region.current.region
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      for s in $(aws ec2 describe-snapshots --profile ${self.input.profile} --region ${self.input.region} --owner-ids self --filters Name=tag-key,Values=ai-remediation-finding --query 'Snapshots[].SnapshotId' --output text); do
        echo "Deleting evidence snapshot $s"
        aws ec2 delete-snapshot --profile ${self.input.profile} --region ${self.input.region} --snapshot-id $s
      done
    EOT
  }
}
