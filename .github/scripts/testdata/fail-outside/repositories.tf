resource "github_repository" "x" {
}

module "ci_roles" {
  source = "./m"
}
resource "aws_s3_bucket_versioning" "terraform_state" {
}
