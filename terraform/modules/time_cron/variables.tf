variable "project_name" { type = string }
variable "environment" { type = string }
variable "api_url" {
  type = string
  validation {
    condition     = can(regex("^https://[^/]+/?$", var.api_url))
    error_message = "Clock API URL must be an HTTPS origin with a trusted certificate."
  }
}
variable "cron_token" {
  type      = string
  sensitive = true
  validation {
    condition     = length(var.cron_token) >= 32
    error_message = "The clock requires a dedicated secret of at least 32 characters."
  }
}
variable "enabled" { type = bool }
