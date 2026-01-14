terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# -----------------------------------------------------------------------------
# Local Variables
# -----------------------------------------------------------------------------

locals {
  labels = {
    managed-by = "terraform"
    game       = var.game.name
  }

  cloud_init_vars = {
    game_name           = var.game.name
    game_image          = var.game.image
    game_port           = var.game.port
    game_container_port = var.game.container_port
    game_protocol       = var.game.protocol
    game_data_path      = var.game.data_path
    game_environment    = var.game.environment

    idle_shutdown_minutes  = var.idle_shutdown_minutes
    minimum_uptime_minutes = var.minimum_uptime_minutes
  }
}

resource "random_id" "suffix" {
  byte_length = 4
}

# -----------------------------------------------------------------------------
# VPC Network
# -----------------------------------------------------------------------------

resource "google_compute_network" "game" {
  name                    = "${var.game.name}-vpc-${random_id.suffix.hex}"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "game" {
  name          = "${var.game.name}-subnet-${random_id.suffix.hex}"
  ip_cidr_range = "10.0.0.0/24"
  region        = var.region
  network       = google_compute_network.game.id
}

# -----------------------------------------------------------------------------
# Compute Instance (boot disk stores game data)
# -----------------------------------------------------------------------------

resource "google_compute_instance" "game_server" {
  name         = "${var.game.name}-server-${random_id.suffix.hex}"
  machine_type = var.machine_type
  zone         = var.zone

  boot_disk {
    auto_delete = false # Keep disk when VM stops
    initialize_params {
      image = "cos-cloud/cos-arm64-stable"
      size  = var.disk_size_gb
      type  = "hyperdisk-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.game.id
    access_config {
      network_tier = "STANDARD"
    }
  }

  metadata = {
    user-data                  = templatefile("${path.module}/templates/cloud-init.yaml", local.cloud_init_vars)
    block-project-ssh-keys     = "TRUE"
    serial-port-enable         = "TRUE"
    serial-port-logging-enable = "TRUE"
  }

  tags = ["${var.game.name}-server"]

  labels = local.labels

  service_account {
    scopes = ["logging-write", "monitoring-write"]
  }

  lifecycle {
    ignore_changes = [desired_status]
  }

  shielded_instance_config {
    enable_secure_boot          = false
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  scheduling {
    preemptible        = false
    automatic_restart  = true
    provisioning_model = "STANDARD"
  }
}

# -----------------------------------------------------------------------------
# Firewall - Ingress (allow only game port)
# -----------------------------------------------------------------------------

resource "google_compute_firewall" "game_ingress" {
  name    = "${var.game.name}-ingress-${random_id.suffix.hex}"
  network = google_compute_network.game.id

  direction = "INGRESS"
  priority  = 1000

  allow {
    protocol = var.game.protocol
    ports    = [tostring(var.game.port)]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["${var.game.name}-server"]
}

# -----------------------------------------------------------------------------
# Firewall - Egress (allow only HTTPS)
# -----------------------------------------------------------------------------

resource "google_compute_firewall" "allow_https_egress" {
  name    = "${var.game.name}-allow-https-egress-${random_id.suffix.hex}"
  network = google_compute_network.game.id

  direction = "EGRESS"
  priority  = 1000

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }

  destination_ranges = ["0.0.0.0/0"]
  target_tags        = ["${var.game.name}-server"]
}

resource "google_compute_firewall" "deny_egress" {
  name    = "${var.game.name}-deny-egress-${random_id.suffix.hex}"
  network = google_compute_network.game.id

  direction = "EGRESS"
  priority  = 65534

  deny {
    protocol = "all"
  }

  destination_ranges = ["0.0.0.0/0"]
  target_tags        = ["${var.game.name}-server"]
}

# -----------------------------------------------------------------------------
# Cloud Function
# -----------------------------------------------------------------------------

data "archive_file" "function_source" {
  type        = "zip"
  output_path = "${path.module}/.terraform/function-source.zip"
  source_dir  = "${path.module}/function"
}

resource "google_storage_bucket" "function_bucket" {
  name     = "${var.project_id}-${var.game.name}-fn-${random_id.suffix.hex}"
  location = var.region

  uniform_bucket_level_access = true
  labels                      = local.labels

  lifecycle_rule {
    condition {
      age = 7
    }
    action {
      type = "Delete"
    }
  }
}

resource "google_storage_bucket_object" "function_source" {
  name   = "function-source-${data.archive_file.function_source.output_md5}.zip"
  bucket = google_storage_bucket.function_bucket.name
  source = data.archive_file.function_source.output_path
}

resource "google_cloudfunctions2_function" "start_server" {
  name     = "${var.game.name}-start-${random_id.suffix.hex}"
  location = var.region

  build_config {
    runtime     = "python312"
    entry_point = "start_server"

    source {
      storage_source {
        bucket = google_storage_bucket.function_bucket.name
        object = google_storage_bucket_object.function_source.name
      }
    }
  }

  service_config {
    max_instance_count = 1
    min_instance_count = 0
    available_memory   = "256M"
    timeout_seconds    = 60

    environment_variables = {
      PROJECT_ID    = var.project_id
      ZONE          = var.zone
      INSTANCE_NAME = google_compute_instance.game_server.name
      SECRET_TOKEN  = var.secret_token
      GAME_PORT     = var.game.port
      DNS_DOMAIN    = var.dns_domain
      DNS_TOKEN     = var.dns_token
    }

    ingress_settings               = "ALLOW_ALL"
    all_traffic_on_latest_revision = true
  }

  labels = local.labels
}

resource "google_cloud_run_service_iam_member" "invoker" {
  project  = var.project_id
  location = var.region
  service  = google_cloudfunctions2_function.start_server.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# -----------------------------------------------------------------------------
# IAM
# -----------------------------------------------------------------------------

resource "google_project_iam_member" "function_compute_admin" {
  project = var.project_id
  role    = "roles/compute.instanceAdmin.v1"
  member  = "serviceAccount:${var.project_id}@appspot.gserviceaccount.com"
}
