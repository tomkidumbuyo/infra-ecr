# Configuration only: no Terraform apply or hosted deployment is performed here.
resource "random_password" "time_cron" {
  length  = 64
  special = false
}
variable "time_cron_enabled" {
  type        = bool
  default     = true
  description = "Enable seven clock boundary jobs when the matching backend /time endpoint release is deployed."
}
module "time_cron" {
  source       = "../../modules/time_cron"
  project_name = "workwife"
  environment  = var.environment
  api_url      = "https://${local.backend_api_domain}"
  cron_token   = random_password.time_cron.result
  enabled      = var.time_cron_enabled
  depends_on   = [module.backend]
}
output "time_cron_failed_ticks_queue_url" { value = module.time_cron.dead_letter_queue_url }
