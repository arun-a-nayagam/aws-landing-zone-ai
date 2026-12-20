variable "name" {
  description = "Name prefix for everything this module creates"
}

variable "region" {
  description = "AWS region, e.g. eu-west-2"
}

variable "vpc_cidr" {
  description = "IP range for the VPC"
}

variable "subnets" {
  description = "Private subnets: availability zone => IP range"
  type        = map(string)
}
