# No `project` set here on purpose: at the first apply, var.project_id does
# not exist yet - google_project.app below is what creates it. Every
# resource in this folder sets its own `project` argument explicitly.
provider "google" {}
