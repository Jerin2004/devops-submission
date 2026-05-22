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

# ── VPC ──────────────────────────────────────────────────────────────────────
resource "google_compute_network" "devops_vpc" {
  name                    = "devops-vpc"
  auto_create_subnetworks = false
}

# ── Private Subnet ───────────────────────────────────────────────────────────
resource "google_compute_subnetwork" "devops_subnet" {
  name          = "devops-subnet"
  ip_cidr_range = "10.0.1.0/24"
  region        = var.region
  network       = google_compute_network.devops_vpc.id
}

# ── Firewall: allow internal subnet traffic (RPC/WebSocket between VMs) ──────
resource "google_compute_firewall" "allow_internal" {
  name    = "allow-internal"
  network = google_compute_network.devops_vpc.name

  allow {
    protocol = "tcp"
  }
  allow {
    protocol = "udp"
  }
  allow {
    protocol = "icmp"
  }

  source_ranges = ["10.0.1.0/24"]
}

# ── Firewall: allow SSH from anywhere (so you can log in) ────────────────────
resource "google_compute_firewall" "allow_ssh" {
  name    = "allow-ssh"
  network = google_compute_network.devops_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["0.0.0.0/0"]
}

# ── Firewall: allow public HTTP on port 3111 — ONLY on the engine VM ─────────
resource "google_compute_firewall" "allow_api_public" {
  name    = "allow-api-public"
  network = google_compute_network.devops_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["3111"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["api-gateway"]
}

# ── Cloud Router + NAT (so private VMs can reach the internet for apt/git) ───
resource "google_compute_router" "router" {
  name    = "devops-router"
  region  = var.region
  network = google_compute_network.devops_vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "devops-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# ── VM 1: Engine (public IP, tagged api-gateway) ──────────────────────────────
resource "google_compute_instance" "vm_engine" {
  name         = "vm-engine"
  machine_type = "e2-medium"
  zone         = var.zone
  tags         = ["api-gateway"]

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.devops_subnet.id
    # Public IP
    access_config {}
  }

  metadata_startup_script = file("${path.module}/../scripts/setup-engine.sh")
}

# ── VM 2: Inference Worker (NO public IP) ────────────────────────────────────
resource "google_compute_instance" "vm_inference" {
  name         = "vm-inference"
  machine_type = "e2-medium"
  zone         = var.zone

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.devops_subnet.id
    # No access_config = no public IP
  }

  metadata = {
    engine-ip = google_compute_instance.vm_engine.network_interface[0].network_ip
  }

  metadata_startup_script = templatefile("${path.module}/../scripts/setup-inference.sh", {
    engine_ip = google_compute_instance.vm_engine.network_interface[0].network_ip
  })

  depends_on = [google_compute_instance.vm_engine]
}

# ── VM 3: Caller Worker (NO public IP) ───────────────────────────────────────
resource "google_compute_instance" "vm_caller" {
  name         = "vm-caller"
  machine_type = "e2-medium"
  zone         = var.zone

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.devops_subnet.id
    # No access_config = no public IP
  }

  metadata_startup_script = templatefile("${path.module}/../scripts/setup-caller.sh", {
    engine_ip = google_compute_instance.vm_engine.network_interface[0].network_ip
  })

  depends_on = [google_compute_instance.vm_engine]
}
