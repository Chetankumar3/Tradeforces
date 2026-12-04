# Shared short random suffix for globally-unique names (GCS buckets) and for
# names GCP reserves for a while after deletion (Cloud SQL, Pub/Sub topics),
# so re-running this against a fresh project never collides with a prior
# attempt. The original main.tf hand-picked a one-off number ("-6291") for
# the same reason.
resource "random_id" "suffix" {
  byte_length = 3
}

# ==========================================
# Buckets
# ==========================================
# Bucket names are globally unique across ALL of GCS, not just this
# project, hence the suffix instead of reusing the exact literal names.

resource "google_storage_bucket" "submissions_bucket" {
  name          = "${var.submissions_bucket_name}-${random_id.suffix.hex}"
  location      = var.region
  force_destroy = true

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced" # Ensures no one can make it public

  # CORS Policy for frontend
  cors {
    origin          = var.frontend_origins
    method          = ["PUT", "OPTIONS"]
    response_header = ["Content-Type"]
    max_age_seconds = 3600
  }
}

resource "google_storage_bucket" "app_gcs" {
  name                        = "${var.config_bucket_name}-${random_id.suffix.hex}"
  location                    = var.region
  force_destroy               = true
  uniform_bucket_level_access = true
}

resource "google_storage_bucket_object" "env_file" {
  name   = ".env"
  bucket = google_storage_bucket.app_gcs.name

  content = templatefile("${path.module}/templates/env.tpl", {
    project_id                 = data.terraform_remote_state.setup.outputs.project_id
    artifact_registry_url      = data.terraform_remote_state.setup.outputs.artifact_registry_url
    service_account_email      = data.terraform_remote_state.setup.outputs.service_account_email
    jwt_secret                 = var.jwt_secret
    gcs_bucket_name            = google_storage_bucket.submissions_bucket.name
    queue1_name                = google_pubsub_topic.queue1_submissions.name
    queue1_subscription_name   = google_pubsub_subscription.queue1_pull_sub.name
    queue2_name                = google_pubsub_topic.queue2_microvms.name
    queue2_subscription_name   = google_pubsub_subscription.queue2_pull_sub.name
    redis_host                 = google_redis_instance.cache.host
    db_private_ip              = google_sql_database_instance.app_db.private_ip_address
    db_name                    = google_sql_database.app_db_database.name
    db_user                    = google_sql_user.db_user.name
    db_password                = google_sql_user.db_user.password
    redpanda_bootstrap_servers = var.redpanda_bootstrap_servers
    redpanda_sasl_username     = var.redpanda_sasl_username
    redpanda_sasl_password     = var.redpanda_sasl_password
    redpanda_results_topic     = var.redpanda_results_topic
  })
}

# k3s.yaml hardcoded the old project's Artifact Registry path in every image
# reference, so it's rendered from a template rather than copied verbatim.
resource "google_storage_bucket_object" "k3s_manifest" {
  name   = "k3s.yaml"
  bucket = google_storage_bucket.app_gcs.name

  content = templatefile("${path.module}/templates/k3s.yaml.tpl", {
    artifact_registry_url = data.terraform_remote_state.setup.outputs.artifact_registry_url
  })
}

# Key for the SA created in setup/, used only as the imagePullSecret inside
# the k3s cluster (kubectl can't use GCE metadata credentials directly).
# Generated here and written straight into the bucket - never touches local
# disk, unlike the original hand-created gar-key.json.
resource "google_service_account_key" "gar_key" {
  service_account_id = data.terraform_remote_state.setup.outputs.service_account_name
}

resource "google_storage_bucket_object" "gar_key_file" {
  name    = "gar-key.json"
  bucket  = google_storage_bucket.app_gcs.name
  content = base64decode(google_service_account_key.gar_key.private_key)
}

resource "google_storage_bucket_object" "machine_setup_script" {
  name   = "machine-setup.sh"
  bucket = google_storage_bucket.app_gcs.name
  source = "${path.module}/templates/machine-setup.sh"
}
