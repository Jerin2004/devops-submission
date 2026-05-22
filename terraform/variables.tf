variable "project_id" {
  description = "Your GCP project ID (find it in the GCP console)"
  type        = string
}

variable "region" {
  description = "GCP region to deploy into"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone to deploy VMs into"
  type        = string
  default     = "us-central1-a"
}
