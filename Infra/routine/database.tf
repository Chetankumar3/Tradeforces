# --- Redis (Memorystore) ---
resource "google_redis_instance" "cache" {
  name               = var.redis_name
  tier               = "STANDARD_HA"
  memory_size_gb     = var.redis_memory_size_gb
  region             = var.region
  location_id        = var.zone
  authorized_network = google_compute_network.app_vpc.id
  connect_mode       = "PRIVATE_SERVICE_ACCESS"

  redis_version = "REDIS_6_X"

  depends_on = [google_service_networking_connection.private_vpc_connection]
}

resource "google_sql_database_instance" "app_db" {
  # Random suffix: Cloud SQL reserves a deleted instance's name for a while,
  # so re-running this against a fresh project never collides.
  name             = "${var.sql_instance_name}-${random_id.suffix.hex}"
  database_version = "POSTGRES_15"
  region           = var.region

  settings {
    tier              = var.sql_tier
    availability_type = "ZONAL"
    disk_autoresize   = false
    disk_size         = 15

    ip_configuration {
      ipv4_enabled    = true
      private_network = google_compute_network.app_vpc.id

      dynamic "authorized_networks" {
        for_each = var.sql_authorized_networks
        content {
          name  = authorized_networks.value.name
          value = authorized_networks.value.value
        }
      }
    }

    backup_configuration {
      enabled = true
    }

    insights_config {
      query_insights_enabled  = true
      query_string_length     = 1024
      record_application_tags = false
      record_client_address   = false
    }
  }

  deletion_protection = false
  depends_on          = [google_service_networking_connection.private_vpc_connection]
}

resource "google_sql_database" "app_db_database" {
  name     = var.db_name
  instance = google_sql_database_instance.app_db.name
}

resource "google_sql_user" "db_user" {
  name     = var.db_user
  instance = google_sql_database_instance.app_db.name
  password = var.db_password
}
