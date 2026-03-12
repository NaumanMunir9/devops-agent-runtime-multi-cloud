output "service_url"            { value = google_cloud_run_v2_service.agent.uri }
output "service_name"           { value = google_cloud_run_v2_service.agent.name }
output "service_id"             { value = google_cloud_run_v2_service.agent.id }
output "service_account_email"  { value = google_service_account.agent.email }
output "service_account_id"     { value = google_service_account.agent.id }
output "latest_revision"        { value = google_cloud_run_v2_service.agent.latest_ready_revision }
