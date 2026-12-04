output "project_id" {
  value = google_project.app.project_id
}

output "project_number" {
  value = google_project.app.number
}

output "service_account_email" {
  value = google_service_account.artifact_puller.email
}

output "service_account_name" {
  description = "Fully-qualified resource name, needed by routine/ to mint a key for this SA."
  value       = google_service_account.artifact_puller.name
}

output "artifact_registry_location" {
  value = var.artifact_registry_location
}

output "artifact_registry_repo_id" {
  value = google_artifact_registry_repository.tradeforces.repository_id
}

output "artifact_registry_url" {
  value = "${var.artifact_registry_location}-docker.pkg.dev/${google_project.app.project_id}/${google_artifact_registry_repository.tradeforces.repository_id}"
}

output "custom_image_self_link" {
  value = google_compute_image.ubuntu_nested_virt.self_link
}
