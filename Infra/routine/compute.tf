resource "google_compute_instance" "app_sandbox" {
  name         = "app-gce-01"
  machine_type = var.gce_machine_type
  zone         = var.zone

  # Network tag maps to the firewall rules above
  tags = ["app-node"]

  # Allows Hardware virtualization
  advanced_machine_features {
    enable_nested_virtualization = true
  }

  reservation_affinity {
    type = "ANY_RESERVATION"
  }

  boot_disk {
    initialize_params {
      image = data.terraform_remote_state.setup.outputs.custom_image_self_link
      size  = 30
      type  = "pd-balanced"
    }
  }

  network_interface {
    network    = google_compute_network.app_vpc.id
    subnetwork = google_compute_subnetwork.app_subnet.id
    access_config {
      // Ephemeral public IP
    }
  }

  metadata_startup_script = replace(<<-EOF
    #!/bin/bash

    exec > /var/log/startup-script.log 2>&1

    mkdir -p /root/myapp
    cd /root/myapp

    echo "Waiting for apt lock..."
    while fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do
      sleep 2
    done

    apt-get update
    apt-get install -y apt-transport-https ca-certificates curl gnupg lsb-release nano unzip

    gcloud storage cp -r gs://${google_storage_bucket.app_gcs.name}/* .

    chmod +x machine-setup.sh
    ./machine-setup.sh


  EOF
  , "\r", "")

  service_account {
    email  = data.terraform_remote_state.setup.outputs.service_account_email
    scopes = ["cloud-platform"]
  }

  depends_on = [
    google_storage_bucket_object.machine_setup_script,
    google_storage_bucket_object.env_file,
    google_storage_bucket_object.k3s_manifest,
    google_storage_bucket_object.gar_key_file,
  ]

  # Ensure the instance stops/starts properly if GCP does maintenance
  # Required when nested virtualization is enabled
  scheduling {
    on_host_maintenance = "TERMINATE"
  }
}
