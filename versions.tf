terraform {
  # >= 1.10 for the S3 backend's native `use_lockfile` locking (ADR-0010).
  required_version = ">= 1.10"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    # Needed for modules/aws/tf-iams/ (ADR-0019/ADR-0020) -- generates the AWS
    # IAM role pair for every Terraform-consuming repo except infra-terraform
    # itself, which is in state-backend.tf.
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.56"
    }
  }

  # Bucket/region are supplied via -backend-config at init time (see
  # .github/workflows/*.yml and README.md#state), not hardcoded here --
  # they're account-specific values (the bucket itself is managed in
  # state-backend.tf, ADR-0026), not a fixed part of this config. See
  # ADR-0010.
  backend "s3" {}
}
