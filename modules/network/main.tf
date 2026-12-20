# A small private network in the Audit account for the "decide" Lambda.
# There is NO internet gateway and NO NAT gateway: nothing in here can reach the internet.
# The only way out is a private "interface endpoint" to Amazon Bedrock, so the call
# to Claude never leaves the AWS network.

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true # needed so the Bedrock endpoint's private DNS name works
  enable_dns_hostnames = true

  tags = { Name = var.name }
}

resource "aws_subnet" "private" {
  for_each = var.subnets

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = each.value

  tags = { Name = "${var.name}-private-${each.key}" }
}

# Security group for the Lambda: it may only talk HTTPS, and only inside the VPC.
resource "aws_security_group" "lambda" {
  name        = "${var.name}-lambda"
  description = "Decide Lambda: HTTPS to the VPC endpoints only"
  vpc_id      = aws_vpc.this.id

  egress {
    description = "HTTPS to VPC endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
}

# Security group for the endpoint: accept HTTPS from the Lambda only.
resource "aws_security_group" "endpoint" {
  name        = "${var.name}-endpoints"
  description = "VPC endpoints: HTTPS from the Lambda security group"
  vpc_id      = aws_vpc.this.id

  ingress {
    description     = "HTTPS from the Lambda"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.lambda.id]
  }
}

# The private door to Bedrock. With private_dns_enabled, the normal Bedrock address
# (bedrock-runtime.eu-west-2.amazonaws.com) resolves to private IPs in our subnets,
# so the Python code needs no special settings.
resource "aws_vpc_endpoint" "bedrock_runtime" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.bedrock-runtime"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [for s in aws_subnet.private : s.id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true

  tags = { Name = "${var.name}-bedrock-runtime" }
}
