# ============================================================
# Service Account — per-agent identity for Cloud Run
# ============================================================

resource "google_service_account" "agent" {
  project      = var.gcp_project_id
  account_id   = "${var.name_prefix}-sa"
  display_name = "Service Account — ${var.name_prefix} Cloud Run agent"
}

# Grant Secret Manager access so runtime can read per-tenant secrets
resource "google_project_iam_member" "secret_accessor" {
  project = var.gcp_project_id
  role    = "roles/secretmanager.secretAccessor"
  member  = "serviceAccount:${google_service_account.agent.email}"
}

# Grant Cloud Trace to emit agent runtime traces
resource "google_project_iam_member" "trace_agent" {
  project = var.gcp_project_id
  role    = "roles/cloudtrace.agent"
  member  = "serviceAccount:${google_service_account.agent.email}"
}

# ============================================================
# Cloud Run v2 Service
# ============================================================

resource "google_cloud_run_v2_service" "agent" {
  name     = var.name_prefix
  location = var.gcp_region
  project  = var.gcp_project_id

  # Internal-only ingress — agents are not publicly accessible
  # Use VPC connector or an authorized SA invoker to reach the service
  ingress = "INGRESS_TRAFFIC_INTERNAL_ONLY"

  template {
    service_account = google_service_account.agent.email
    timeout         = "${var.timeout_seconds}s"

    scaling {
      min_instance_count = var.min_instances # 1 = no cold starts; 0 = scale to zero (sandbox)
      max_instance_count = var.max_instances
    }

    containers {
      name  = var.agent_name
      image = var.image_uri

      resources {
        limits = {
          cpu    = var.cpu_limit    # "1000m", "2000m", "4000m"
          memory = var.memory_limit # "512Mi", "1Gi", "2Gi"
        }
        # CPU only allocated during request processing when min_instances == 0
        cpu_idle          = var.min_instances == 0
        startup_cpu_boost = true # Extra CPU during cold startup to reduce latency
      }

      # Secrets from GCP Secret Manager — mounted as environment variables
      dynamic "env" {
        for_each = var.secret_env_vars
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = env.value.secret_id
              version = env.value.version
            }
          }
        }
      }

      # Plain (non-sensitive) environment variables
      dynamic "env" {
        for_each = var.plain_env_vars
        content {
          name  = env.key
          value = env.value
        }
      }

      # Startup probe — allows slower-starting agents (model loading, DB connect)
      startup_probe {
        http_get {
          path = var.health_check_path
          port = 8080
        }
        initial_delay_seconds = 10
        timeout_seconds       = 5
        period_seconds        = 5
        failure_threshold     = 10 # 50s total startup budget
      }

      # Liveness probe — restarts container if agent stops responding
      liveness_probe {
        http_get {
          path = var.health_check_path
          port = 8080
        }
        timeout_seconds   = 5
        period_seconds    = 30
        failure_threshold = 3
      }
    }

    labels = {
      agent      = var.agent_name
      env        = var.environment
      managed-by = "terraform"
    }
  }

  # New revisions receive 100% traffic immediately
  traffic {
    type    = "TRAFFIC_TARGET_ALLOCATION_TYPE_LATEST"
    percent = 100
  }

  lifecycle {
    # GitHub Actions redeploys with new image tags — ignore drift on this field
    ignore_changes = [template[0].containers[0].image]
  }
}

# ============================================================
# IAM — who can invoke this Cloud Run service
# ============================================================

resource "google_cloud_run_v2_service_iam_member" "invokers" {
  for_each = toset(var.invoker_service_accounts)

  project  = var.gcp_project_id
  location = var.gcp_region
  name     = google_cloud_run_v2_service.agent.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${each.value}"
}
