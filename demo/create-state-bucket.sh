#!/usr/bin/env bash
# One-off: create the S3 bucket that stores Terraform state.
# Usage: ./demo/create-state-bucket.sh <unique-bucket-name>
set -euo pipefail
BUCKET="${1:?give a globally unique bucket name}"
PROFILE="${AWS_PROFILE:-demo-management}"
REGION=eu-west-2

aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" --profile "$PROFILE" \
  --create-bucket-configuration LocationConstraint="$REGION"
aws s3api put-bucket-versioning --bucket "$BUCKET" --profile "$PROFILE" \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$BUCKET" --profile "$PROFILE" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "Created s3://$BUCKET. Put its name in deployments/backend.hcl and deployments/dev/demo/terraform.tfvars."
