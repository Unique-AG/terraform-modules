terraform {
  required_version = ">= 1.12"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.63"
    }
    # The gateway's rate limits exist only through Cloud Control.
    awscc = {
      source  = "hashicorp/awscc"
      version = "~> 1.97"
    }
  }
}
