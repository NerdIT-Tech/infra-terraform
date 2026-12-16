variable "operator_user_name" {
  description = "Name of the IAM user you sign in to the console as. Its only permission is to assume the read-only role, with MFA."
  type        = string

  # tf-iams' role_name_globs ("*-plan", "*-apply") scope the per-repo CI role
  # permissions. A name inside them would overlap with those grants.
  validation {
    condition     = !endswith(var.operator_user_name, "-plan") && !endswith(var.operator_user_name, "-apply")
    error_message = "The operator user name must not end in \"-plan\" or \"-apply\": those globs belong to the per-repo CI roles."
  }
}

variable "role_name" {
  description = "Name of the read-only IAM role."
  type        = string
  default     = "read-only"

  # tf-iams' role_name_globs ("*-plan", "*-apply") scope the per-repo CI role
  # permissions. A name inside them would overlap with those grants.
  validation {
    condition     = !endswith(var.role_name, "-plan") && !endswith(var.role_name, "-apply")
    error_message = "The role name must not end in \"-plan\" or \"-apply\": those globs belong to the per-repo CI roles."
  }
}

variable "max_session_duration" {
  description = "Longest a read-only role session lasts, in seconds. AWS allows 3600 (one hour) to 43200 (12 hours)."
  type        = number
  default     = 3600

  validation {
    condition     = var.max_session_duration >= 3600 && var.max_session_duration <= 43200
    error_message = "max_session_duration must be from 3600 to 43200 seconds."
  }
}

variable "account_id" {
  description = "ID of the AWS account that holds the user and role. The module builds every ARN from it, so the ARNs are known at plan time."
  type        = string
}
