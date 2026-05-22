output "engine_public_ip" {
  description = "Public IP of the engine VM — use this in your curl command"
  value       = google_compute_instance.vm_engine.network_interface[0].access_config[0].nat_ip
}

output "engine_private_ip" {
  description = "Private IP of the engine (used by inference and caller workers)"
  value       = google_compute_instance.vm_engine.network_interface[0].network_ip
}

output "inference_private_ip" {
  description = "Private IP of the inference worker VM"
  value       = google_compute_instance.vm_inference.network_interface[0].network_ip
}

output "caller_private_ip" {
  description = "Private IP of the caller worker VM"
  value       = google_compute_instance.vm_caller.network_interface[0].network_ip
}

output "api_endpoint" {
  description = "Full URL to hit the inference API"
  value       = "http://${google_compute_instance.vm_engine.network_interface[0].access_config[0].nat_ip}:3111/v1/chat/completions"
}
