# =============================================================================
# File: cloud/gcp/terraform/main.tf
# Description: Terraform configuration to provision GCP VM for auto-scaling.
#              Optional alternative to shell scripts.
#
# Usage:
#   terraform init
#   terraform plan
#   terraform apply
#   terraform destroy
# =============================================================================

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# ── Variables ─────────────────────────────────────────────────────────────────
variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone"
  type        = string
  default     = "us-central1-a"
}

variable "machine_type" {
  description = "GCP machine type"
  type        = string
  default     = "n1-standard-2"
}

# ── Firewall Rule ─────────────────────────────────────────────────────────────
resource "google_compute_firewall" "allow_web" {
  name    = "allow-autoscale-web"
  network = "default"

  allow {
    protocol = "tcp"
    ports    = ["22", "80", "443", "5000"]
  }

  target_tags   = ["http-server"]
  source_ranges = ["0.0.0.0/0"]
}

# ── VM Instance ───────────────────────────────────────────────────────────────
resource "google_compute_instance" "autoscale_vm" {
  name         = "autoscale-vm-terraform"
  machine_type = var.machine_type
  zone         = var.zone

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = 20
      type  = "pd-standard"
    }
  }

  network_interface {
    network = "default"
    access_config {}   # Assigns ephemeral external IP
  }

  tags = ["http-server"]

  metadata_startup_script = file("${path.module}/../deploy_app.sh")

  labels = {
    purpose = "autoscale-demo"
    created = "terraform"
  }
}

# ── Outputs ───────────────────────────────────────────────────────────────────
output "instance_name" {
  value = google_compute_instance.autoscale_vm.name
}

output "external_ip" {
  value       = google_compute_instance.autoscale_vm.network_interface[0].access_config[0].nat_ip
  description = "External IP of the provisioned VM"
}

output "app_url" {
  value = "http://${google_compute_instance.autoscale_vm.network_interface[0].access_config[0].nat_ip}:5000"
}
