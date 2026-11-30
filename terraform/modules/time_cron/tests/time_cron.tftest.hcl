mock_provider "aws" {
  mock_resource "aws_cloudwatch_event_connection" {
    defaults = { arn = "arn:aws:events:us-east-1:123456789012:connection/synthetic/00000000-0000-0000-0000-000000000000" }
  }
  mock_resource "aws_cloudwatch_event_api_destination" {
    defaults = { arn = "arn:aws:events:us-east-1:123456789012:api-destination/synthetic/00000000-0000-0000-0000-000000000000" }
  }
  mock_resource "aws_cloudwatch_event_rule" {
    defaults = { arn = "arn:aws:events:us-east-1:123456789012:rule/synthetic-time" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/synthetic-time" }
  }
  mock_resource "aws_sqs_queue" {
    defaults = { arn = "arn:aws:sqs:us-east-1:123456789012:synthetic-time-failed", id = "https://sqs.us-east-1.amazonaws.com/123456789012/synthetic-time-failed" }
  }
}
variables {
  project_name = "workwife"
  environment  = "synthetic"
  api_url      = "https://api.example.test"
  cron_token   = "synthetic-private-clock-test-token-0123456789"
  enabled      = true
}
run "seven_clock_periods" {
  command = plan
  assert {
    condition     = length(aws_cloudwatch_event_rule.clock) == 7 && length(aws_cloudwatch_event_target.clock) == 7
    error_message = "All seven clock periods need their own rule and API target."
  }
  assert {
    condition     = alltrue([for rule in aws_cloudwatch_event_rule.clock : rule.schedule_expression == "cron(* * * * ? *)" && rule.state == "ENABLED"])
    error_message = "Every UTC minute must check each timezone-aware boundary."
  }
  assert {
    condition     = alltrue([for target in aws_cloudwatch_event_target.clock : target.input_transformer[0].input_paths.occurred_at == "$.time" && target.retry_policy[0].maximum_retry_attempts == 10 && length(target.dead_letter_config) == 1])
    error_message = "Retry must retain the scheduled time and have a dead-letter queue."
  }
  assert {
    condition     = alltrue([for period, destination in aws_cloudwatch_event_api_destination.clock : destination.invocation_endpoint == "https://api.example.test/time/ticks/${period}" && destination.http_method == "POST"])
    error_message = "Clock targets must use the canonical authenticated POST endpoints."
  }
}
run "disabled_until_ready" {
  command = plan
  variables { enabled = false }
  assert {
    condition     = alltrue([for rule in aws_cloudwatch_event_rule.clock : rule.state == "DISABLED"])
    error_message = "Operators must be able to retain resources with scheduling disabled."
  }
}
