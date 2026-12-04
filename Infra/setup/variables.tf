variable "project_id" {
  description = "Globally-unique ID for the NEW GCP project. Must not already exist."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be 6-30 chars, lowercase letters/digits/hyphens, starting with a letter."
  }
}

variable "project_name" {
  description = "Human-readable display name for the project."
  type        = string
  default     = "Tradeforces"
}

variable "billing_account" {
  description = <<-EOT
    Existing Cloud Billing account ID (format XXXXXX-XXXXXX-XXXXXX) to link the new project to.
    Terraform/the GCP API cannot create a brand-new billing account - a human has to add a
    payment method in the console once. Get an existing ID with: gcloud billing accounts list
  EOT
  type        = string
}

variable "org_id" {
  description = "Organization ID to create the project under. Leave null for a personal (non-Workspace) account with no organization."
  type        = string
  default     = null
}

variable "folder_id" {
  description = "Folder ID to create the project under, instead of org_id directly."
  type        = string
  default     = null
}

variable "activate_apis" {
  description = "APIs to enable on the new project."
  type        = list(string)
  default = [
    "serviceusage.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "compute.googleapis.com",
    "servicenetworking.googleapis.com",
    "redis.googleapis.com",
    "sqladmin.googleapis.com",
    "pubsub.googleapis.com",
    "storage.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com",
    "monitoring.googleapis.com",
  ]
}

variable "artifact_registry_location" {
  description = "Region for the Artifact Registry Docker repo."
  type        = string
  default     = "us-central1"
}

variable "artifact_registry_repo_id" {
  type    = string
  default = "tradeforces"
}

variable "service_account_id" {
  description = "Account ID (local part of the email) for the service account used by the GCE node and as the Artifact Registry puller identity."
  type        = string
  default     = "artifact-registry-puller"
}

variable "custom_image_name" {
  type    = string
  default = "ubuntu-nested-virt"
}

variable "source_image_family" {
  description = "Public base image family the nested-virtualization-enabled custom image is built from."
  type        = string
  default     = "ubuntu-2204-lts"
}
