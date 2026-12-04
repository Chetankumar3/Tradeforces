# Infra

Two Terraform configs, applied in order:

- **`setup/`** — one-time per GCP account: creates the project, links
  billing, enables APIs, creates the service account + IAM grants, the
  Artifact Registry repo, and the nested-virt custom image.
- **`routine/`** — the app stack (VPC, firewall, buckets, GCE sandbox,
  Cloud SQL, Memorystore, Pub/Sub). This is the old `main.tf` split into
  files, now reading `setup`'s outputs instead of hardcoded IDs. You'll
  re-run this one far more often than `setup`.

The old root `Infra/main.tf` and its state are untouched — still the live
config for the existing project, unaffected by any of this.

## Deploy

```
cd setup  && cp terraform.tfvars.example terraform.tfvars  # fill in, then:
terraform init && terraform apply

cd ../routine && cp terraform.tfvars.example terraform.tfvars  # fill in, then:
terraform init && terraform apply
```

## Can't be automated

Billing account creation (needs a human payment method in the console once),
the first `gcloud auth application-default login`, possible quota increases
on a fresh account, pushing the actual app images into the new registry, and
the external Redpanda account.
