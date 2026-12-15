variable "github_owner" {
  description = "GitHub organization that owns the managed repositories."
  type        = string
  default     = "NerdIT-Tech"
}

variable "state_bucket_name" {
  description = "Name of the shared Terraform state bucket, managed in trust-root.tf (same value as the TF_STATE_BUCKET Actions variable, which the backend also uses). No default -- bucket names are global across all of AWS, so it's an account-specific value."
  type        = string
}

variable "acme_email" {
  description = "Contact address for gitops's ACME certificates. Declared as gitops's ACME_EMAIL Actions variable. No default, so the address is not committed to this public repo; CI passes it from the ACME_EMAIL variable (TF_VAR_acme_email)."
  type        = string

  # GitHub rejects an empty Actions variable value (422), which surfaced at
  # apply (#183). An unset ACME_EMAIL makes CI pass "", so fail at plan instead.
  validation {
    condition     = trimspace(var.acme_email) != ""
    error_message = "acme_email is empty. Set the ACME_EMAIL Actions variable on infra-terraform (CI passes it as TF_VAR_acme_email)."
  }
}
