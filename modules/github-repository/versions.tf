terraform {
  required_version = "~> 1.10"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    # Only used when var.ci is set (calls modules/aws/tf-iams, ADR-0005).
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.56"
    }
  }
}
