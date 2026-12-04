output "app_instance_external_ip" {
  value = google_compute_instance.app_sandbox.network_interface[0].access_config[0].nat_ip
}

output "submissions_bucket_name" {
  value = google_storage_bucket.submissions_bucket.name
}

output "config_bucket_name" {
  value = google_storage_bucket.app_gcs.name
}

output "sql_instance_private_ip" {
  value = google_sql_database_instance.app_db.private_ip_address
}

output "redis_host" {
  value = google_redis_instance.cache.host
}
