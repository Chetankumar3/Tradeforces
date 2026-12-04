# ==========================================
# Project
# ==========================================
# Creating the project itself requires the identity running Terraform to
# have "Project Creator" (org/folder level, or nothing extra needed for a
# personal account) and "Billing Account User" on var.billing_account.
# See ../README.md.

resource "google_project" "app" {
  name       = var.project_name
  project_id = var.project_id

  billing_account = var.billing_account
  org_id          = var.org_id
  folder_id       = var.folder_id

  # Avoid accidental `terraform destroy` from deleting the whole project.
  deletion_policy = "PREVENT"
}

# ==========================================
# APIs
# ==========================================

resource "google_project_service" "apis" {
  for_each = toset(var.activate_apis)

  project            = google_project.app.project_id
  service            = each.value
  disable_on_destroy = false
}

# ==========================================
# Shared service account used by the GCE node and application services.
# Although the legacy account_id is "artifact_puller", this identity is not
# limited to pulling images; it also runs vm_creator and its Cloud Build jobs.
# ==========================================

resource "google_service_account" "artifact_puller" {
  project      = google_project.app.project_id
  account_id   = var.service_account_id
  display_name = "Tradeforces application runtime identity"

  depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "artifact_puller_registry_reader" {
  project = google_project.app.project_id
  role    = "roles/artifactregistry.reader"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"
}

resource "google_project_iam_member" "artifact_puller_storage" {
  project = google_project.app.project_id
  role    = "roles/storage.objectAdmin"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"
}

# Cloud Build creates its regional logs bucket when one does not exist, then
# reads its metadata. Grant only those bucket permissions, not Storage Admin.
resource "google_project_iam_custom_role" "cloudbuild_logs_bucket_creator" {
  project     = google_project.app.project_id
  role_id     = "cloudbuild_logs_bucket_creator"
  title       = "Cloud Build Logs Bucket Creator"
  description = "Allows the shared runtime identity to create and inspect Cloud Build's logs bucket."
  permissions = ["storage.buckets.create", "storage.buckets.get"]
  stage       = "GA"
}

resource "google_project_iam_member" "artifact_puller_logs_bucket_creator" {
  project = google_project.app.project_id
  role    = google_project_iam_custom_role.cloudbuild_logs_bucket_creator.name
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"
}

resource "google_project_iam_member" "artifact_puller_pubsub" {
  project = google_project.app.project_id
  role    = "roles/pubsub.editor"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"
}

resource "google_project_iam_member" "artifact_puller_monitoring_viewer" {
  project = google_project.app.project_id
  role    = "roles/monitoring.viewer"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"

  depends_on = [google_project_service.apis]
}

# Lets the SA mint its own signed URLs (e.g. presigned PUT URLs for
# submissions) when running as the attached GCE identity.
resource "google_service_account_iam_member" "artifact_puller_token_creator" {
  service_account_id = google_service_account.artifact_puller.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${google_service_account.artifact_puller.email}"
}

# vm_creator invokes Cloud Build using this same service account as the build
# identity. The first grant permits creating builds; the second permits the
# caller to attach this service account to a build.
resource "google_project_iam_member" "artifact_puller_cloudbuild_editor" {
  project = google_project.app.project_id
  role    = "roles/cloudbuild.builds.editor"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"

  depends_on = [google_project_service.apis]
}

resource "google_service_account_iam_member" "artifact_puller_cloudbuild_user" {
  service_account_id = google_service_account.artifact_puller.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.artifact_puller.email}"
}

resource "google_project_iam_member" "cloudbuild_registry_writer" {
  project = google_project.app.project_id
  role    = "roles/artifactregistry.writer"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"

  depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "cloudbuild_log_writer" {
  project = google_project.app.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.artifact_puller.email}"

  depends_on = [google_project_service.apis]
}

# ==========================================
# Artifact Registry repo the app images are pushed to
# ==========================================

resource "google_artifact_registry_repository" "tradeforces" {
  project       = google_project.app.project_id
  location      = var.artifact_registry_location
  repository_id = var.artifact_registry_repo_id
  format        = "DOCKER"

  depends_on = [google_project_service.apis]
}

# ==========================================
# Nested-virtualization-enabled custom image
# ==========================================
# The original config assumed an image called "ubuntu-nested-virt" already
# existed. It doesn't ship from Google - it's a public Ubuntu image with the
# nested-virt license attached, which Terraform CAN build:
# https://cloud.google.com/compute/docs/instances/nested-virtualization/overview
data "google_compute_image" "base_ubuntu" {
  family  = var.source_image_family
  project = "ubuntu-os-cloud"
}

resource "google_compute_image" "ubuntu_nested_virt" {
  project = google_project.app.project_id
  name    = var.custom_image_name

  source_image = data.google_compute_image.base_ubuntu.self_link

  licenses = [
    "https://www.googleapis.com/compute/v1/projects/vm-options/global/licenses/enable-vmx"
  ]

  depends_on = [google_project_service.apis]
}
