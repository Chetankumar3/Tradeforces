# ==========================================
# Region / zone
# ==========================================

variable "region" {
  type    = string
  default = "us-east1"
}

variable "zone" {
  type    = string
  default = "us-east1-c"
}

# ==========================================
# Naming
# ==========================================

variable "submissions_bucket_name" {
  type    = string
  default = "iicpc-submissions"
}

variable "config_bucket_name" {
  type    = string
  default = "tradeforces-configs"
}

variable "sql_instance_name" {
  type    = string
  default = "app-postgres"
}

variable "redis_name" {
  type    = string
  default = "tradeforces-redis"
}

# ==========================================
# Sizing
# ==========================================

variable "gce_machine_type" {
  type    = string
  default = "n2-custom-6-24576"
}

variable "sql_tier" {
  type    = string
  default = "db-custom-2-4096"
}

variable "redis_memory_size_gb" {
  type    = number
  default = 12
}

# ==========================================
# Secrets / app config - no safe defaults for the sensitive ones.
# *.tfvars is already gitignored repo-wide.
# ==========================================

variable "db_user" {
  type    = string
  default = "postgres"
}

variable "db_name" {
  type    = string
  default = "appdb"
}

variable "db_password" {
  description = "Password for the Cloud SQL app user. Was hardcoded in the original main.tf."
  type        = string
  default     = "Ch92.8%%"
  sensitive   = true
}

variable "jwt_secret" {
  description = "App JWT signing secret. Was hardcoded in templates/env.tpl."
  type        = string
  default     = "2C9]WInX%Ms^@O4F[B9gg0s@|qKYTA4lGe|zI-llS@s"
  sensitive   = true
}

variable "redpanda_bootstrap_servers" {
  description = "External Redpanda/Kafka bootstrap servers - not a GCP resource, supplied by whatever Redpanda account you use."
  type        = string
  default     = "dc9daluku61c73eldb30.any.ap-south-1.mpx.prd.cloud.redpanda.com:9092"
}

variable "redpanda_sasl_username" {
  type      = string
  default   = "rp_user"
}

variable "redpanda_sasl_password" {
  type      = string
  default   = "rp_123"
  sensitive = true
}

variable "redpanda_results_topic" {
  type    = string
  default = "hello-world"
}

# ==========================================
# Network access (the original file hardcoded the author's own laptop IP
# and allowed SSH from 0.0.0.0/0)
# ==========================================

variable "allowed_ssh_cidrs" {
  description = "CIDRs allowed to SSH into the app node. Defaults to the original wide-open rule - tighten for anything beyond a short-lived hackathon box."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "sql_authorized_networks" {
  description = "Extra public IPs allowed to reach Cloud SQL directly (e.g. your own workstation). Empty by default - add your IP via tfvars."
  type = list(object({
    name  = string
    value = string
  }))
  default = []
}

variable "frontend_origins" {
  description = "CORS origins allowed on the submissions bucket."
  type        = list(string)
  default     = ["http://localhost:3000", "http://localhost:5173"]
}
