# Stops Terraform with "Unsupported block type". This config runs on OpenTofu
# only, including a hand apply of trust-root.tf (ADR-0013).
language {
  compatible_with {
    opentofu = ">= 1.12"
  }
}

terraform {
  # >= 1.10 for the S3 backend's native `use_lockfile` locking (ADR-0003).
  # CI installs the exact version in .opentofu-version, which must satisfy
  # this constraint.
  required_version = "~> 1.10"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    # Needed for modules/aws/tf-iams/ (ADR-0004) -- generates the AWS
    # IAM role pair for every Terraform-consuming repo except infra-terraform
    # itself, which is in trust-root.tf.
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.56"
    }
  }

  # Bucket/region are supplied via -backend-config at init time (see
  # .github/workflows/*.yml and README.md#state), not hardcoded here --
  # they're account-specific values (the bucket itself is managed in
  # trust-root.tf, ADR-0003), not a fixed part of this config. See
  # ADR-0003.
  backend "s3" {}
}
