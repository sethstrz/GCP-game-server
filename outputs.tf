output "instance_name" {
  description = "Name of the game server instance"
  value       = google_compute_instance.game_server.name
}

output "server_ip" {
  description = "Current public IP (may change on restart)"
  value       = google_compute_instance.game_server.network_interface[0].access_config[0].nat_ip
}

output "game_port" {
  description = "Port the game server runs on"
  value       = var.game.port
}

output "start_server_curl" {
  description = "Curl command to start the server (fill in your secret token)"
  value       = "curl '${google_cloudfunctions2_function.start_server.url}?secret=YOUR_SECRET_TOKEN'"
}

output "start_server_url_with_secret" {
  description = "Complete URL to start the server (keep this secret!)"
  value       = "${google_cloudfunctions2_function.start_server.url}?secret=${var.secret_token}"
  sensitive   = true
}

output "connection_info" {
  description = "How to connect"
  value       = "${google_compute_instance.game_server.network_interface[0].access_config[0].nat_ip}:${var.game.port}"
}
