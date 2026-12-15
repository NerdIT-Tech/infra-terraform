terraform {
  required_version = ">= 1.6"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    # Only used when var.ci is set (calls modules/aws/tf-iams, ADR-0040).
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.56"
    }
  }
}
