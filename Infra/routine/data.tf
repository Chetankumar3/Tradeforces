# Reads the project/service-account/image/registry created once by
# ../setup. Run `terraform apply` in setup/ before this folder.
data "terraform_remote_state" "setup" {
  backend = "local"
  config = {
    path = "${path.module}/../setup/terraform.tfstate"
  }
}
