# ONE CloudTrail in the Management account that records API activity in EVERY account
# of the organization (is_organization_trail), including accounts added later.
# Member accounts can see the trail but cannot stop or change it.
# The first copy of management events is free.

resource "aws_cloudtrail" "org" {
  name                          = var.trail_name
  s3_bucket_name                = var.bucket_name
  is_organization_trail         = true
  is_multi_region_trail         = true # every region, not just eu-west-2
  include_global_service_events = true # IAM, STS and other global services
  enable_log_file_validation    = true # signed digest files prove logs were not edited
}
