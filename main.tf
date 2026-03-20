terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.30"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

variable "project_id" {}
variable "region" { default = "us-central1" }
variable "zone"   { default = "us-central1-a" }



resource "google_compute_network" "vpc" {
  name                    = "task-a-network"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "subnet" {
  name          = "task-a-subnet"
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = "10.10.0.0/24"
}

resource "google_compute_firewall" "allow_http" {
  name    = "allow-http"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["web"]
}



locals {
  startup_script = <<-EOF
    #!/bin/bash
    apt-get update
    apt-get install -y nginx stress-ng

    echo "<h1>$(hostname)</h1>" > /var/www/html/index.html

    systemctl enable nginx
    systemctl restart nginx
  EOF
}



resource "google_compute_instance" "static" {
  count        = 3
  name         = "static-${count.index}"
  machine_type = "e2-micro"
  zone         = var.zone
  tags         = ["web"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    access_config {}
  }

  metadata_startup_script = local.startup_script
}

resource "google_compute_instance_group" "static_group" {
  name      = "static-group"
  zone      = var.zone
  instances = google_compute_instance.static[*].self_link

  named_port {
    name = "http"
    port = 80
  }
}



resource "google_compute_instance_template" "template" {
  name_prefix  = "autoscale-template-"
  machine_type = "e2-micro"
  tags         = ["web"]

  disk {
    source_image = "debian-cloud/debian-12"
    auto_delete  = true
    boot         = true
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    access_config {}
  }

  scheduling {
    preemptible        = true
    automatic_restart  = false
    provisioning_model = "SPOT"
  }

  metadata_startup_script = local.startup_script
}



resource "google_compute_instance_group_manager" "mig" {
  name               = "autoscale-mig"
  zone               = var.zone
  base_instance_name = "autoscale"

  version {
    instance_template = google_compute_instance_template.template.id
  }

  target_size = 1

  named_port {
    name = "http"
    port = 80
  }
}

resource "google_compute_autoscaler" "autoscaler" {
  name   = "autoscaler"
  zone   = var.zone
  target = google_compute_instance_group_manager.mig.id

  autoscaling_policy {
    min_replicas = 1
    max_replicas = 5

    cpu_utilization {
      target = 0.6
    }
  }
}



resource "google_compute_health_check" "hc" {
  name = "health-check"

  http_health_check {
    port = 80
  }
}

resource "google_compute_backend_service" "backend" {
  name          = "backend-service"
  protocol      = "HTTP"
  port_name     = "http"
  timeout_sec   = 10
  health_checks = [google_compute_health_check.hc.id]

  backend {
    group = google_compute_instance_group.static_group.self_link
  }

  backend {
    group = google_compute_instance_group_manager.mig.instance_group
  }
}

resource "google_compute_url_map" "url_map" {
  name            = "url-map"
  default_service = google_compute_backend_service.backend.id
}

resource "google_compute_target_http_proxy" "proxy" {
  name    = "http-proxy"
  url_map = google_compute_url_map.url_map.id
}

resource "google_compute_global_address" "ip" {
  name = "lb-ip"
}

resource "google_compute_global_forwarding_rule" "rule" {
  name       = "forwarding-rule"
  target     = google_compute_target_http_proxy.proxy.id
  ip_address = google_compute_global_address.ip.address
  port_range = "80"
}



output "load_balancer_ip" {
  value = google_compute_global_address.ip.address
}

output "url" {
  value = "http://${google_compute_global_address.ip.address}"
}