resource "aws_iam_openid_connect_provider" "github_actions" {
}

resource "aws_s3_bucket" "terraform_state" {
}

resource "aws_s3_bucket_policy" "terraform_state" {
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
}

resource "aws_s3_bucket_versioning" "terraform_state" {
}

module "infra_terraform_roles" {
  source = "./m"
}

data "aws_caller_identity" "current" {}
moved {
}
