# -----------------------------------------------------------------------------
# Required Configuration
# -----------------------------------------------------------------------------

variable "project_id" {
  description = "Your GCP project ID"
  type        = string
}

variable "secret_token" {
  description = "Secret token required to start the server via Cloud Function. Set via TF_VAR_secret_token env var."
  type        = string
  sensitive   = true
}

# -----------------------------------------------------------------------------
# GCP Region/Zone
# -----------------------------------------------------------------------------

variable "region" {
  description = "GCP region for resources"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone for compute resources"
  type        = string
  default     = "us-central1-a"
}

# -----------------------------------------------------------------------------
# Compute Configuration
# -----------------------------------------------------------------------------

variable "machine_type" {
  description = "GCP machine type"
  type        = string
  default     = "c4a-standard-2"
}

variable "disk_size_gb" {
  description = "Size of the boot disk in GB (stores OS + game data)"
  type        = number
  default     = 10

  validation {
    condition     = var.disk_size_gb >= 10
    error_message = "Boot disk size must be at least 10 GB for Container-Optimized OS."
  }
}

# -----------------------------------------------------------------------------
# DNS Configuration (DuckDNS)
# -----------------------------------------------------------------------------

variable "dns_domain" {
  description = "DuckDNS subdomain (without .duckdns.org)"
  type        = string
  default     = ""
}

variable "dns_token" {
  description = "DuckDNS token. Set via TF_VAR_dns_token env var."
  type        = string
  sensitive   = true
  default     = ""
}

# -----------------------------------------------------------------------------
# Game Server Configuration
# -----------------------------------------------------------------------------

variable "game" {
  description = "Game server configuration"
  type = object({
    name           = string                    # Short name for resources (e.g. "minecraft", "valheim")
    image          = string                    # Docker image to run
    port           = number                    # External port to expose
    container_port = number                    # Port inside the container
    protocol       = optional(string, "tcp")   # "tcp" or "udp"
    data_path      = optional(string, "/data") # Container path for persistent data
    environment    = optional(map(string), {}) # Environment variables for the container
  })

  default = {
    name           = "minecraft"
    image          = "itzg/minecraft-server:latest"
    port           = 46313
    container_port = 25565
    protocol       = "tcp"
    data_path      = "/data"
    environment = {
      EULA        = "TRUE"
      MEMORY      = "7G"
      ONLINE_MODE = "true"
      MAX_PLAYERS = "20"
      DIFFICULTY  = "normal"
      MODE        = "survival"
      MOTD        = "A Minecraft Server"
    }
  }
}

# -----------------------------------------------------------------------------
# Auto-Shutdown Configuration
# -----------------------------------------------------------------------------

variable "idle_shutdown_minutes" {
  description = "Minutes of inactivity before automatic shutdown (0 to disable)"
  type        = number
  default     = 5
}

variable "minimum_uptime_minutes" {
  description = "Minimum minutes the server must be up before considering shutdown"
  type        = number
  default     = 10
}
