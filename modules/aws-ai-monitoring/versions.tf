terraform {
  required_version = "~> 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # Packages the canary in canary/.
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}
