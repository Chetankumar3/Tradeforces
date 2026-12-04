# project comes from setup/'s state, not hardcoded like the original main.tf.
provider "google" {
  project = data.terraform_remote_state.setup.outputs.project_id
  region  = var.region
  zone    = var.zone
}
