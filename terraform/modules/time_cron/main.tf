locals {
  name    = "${var.project_name}-${var.environment}-time"
  periods = toset(["minute", "hour", "day", "week", "month", "quarter", "year"])
  tags    = { Project = var.project_name, Environment = var.environment, Service = "time" }
}

resource "aws_cloudwatch_event_connection" "clock" {
  name               = "${local.name}-cron"
  authorization_type = "API_KEY"
  auth_parameters {
    api_key {
      key   = "Authorization"
      value = "Bearer ${var.cron_token}"
    }
  }
}

resource "aws_cloudwatch_event_api_destination" "clock" {
  for_each                         = local.periods
  name                             = "${local.name}-${each.key}"
  invocation_endpoint              = "${trimsuffix(var.api_url, "/")}/time/ticks/${each.key}"
  http_method                      = "POST"
  invocation_rate_limit_per_second = 1
  connection_arn                   = aws_cloudwatch_event_connection.clock.arn
}

resource "aws_cloudwatch_event_rule" "clock" {
  for_each            = local.periods
  name                = "${local.name}-${each.key}"
  description         = "Check IANA ${each.key} boundaries; the service emits only actual local boundary changes."
  schedule_expression = "cron(* * * * ? *)"
  state               = var.enabled ? "ENABLED" : "DISABLED"
  tags                = local.tags
}

resource "aws_sqs_queue" "failed_ticks" {
  name                      = "${local.name}-failed-ticks"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
  tags                      = local.tags
}

resource "aws_sqs_queue_policy" "failed_ticks" {
  queue_url = aws_sqs_queue.failed_ticks.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Sid       = "ClockRulesOnly", Effect = "Allow", Principal = { Service = "events.amazonaws.com" },
    Action    = "sqs:SendMessage", Resource = aws_sqs_queue.failed_ticks.arn,
    Condition = { ArnEquals = { "aws:SourceArn" = [for rule in aws_cloudwatch_event_rule.clock : rule.arn] } }
  }] })
}

resource "aws_iam_role" "invoke_clock" {
  name = "${local.name}-invoke"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Principal = { Service = "events.amazonaws.com" }, Action = "sts:AssumeRole"
  }] })
  tags = local.tags
}

resource "aws_iam_role_policy" "invoke_clock" {
  name = "invoke-time-api-only"
  role = aws_iam_role.invoke_clock.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect   = "Allow", Action = "events:InvokeApiDestination",
    Resource = [for destination in aws_cloudwatch_event_api_destination.clock : destination.arn]
  }] })
}

resource "aws_cloudwatch_event_target" "clock" {
  for_each  = local.periods
  rule      = aws_cloudwatch_event_rule.clock[each.key].name
  target_id = "clock-${each.key}"
  arn       = aws_cloudwatch_event_api_destination.clock[each.key].arn
  role_arn  = aws_iam_role.invoke_clock.arn
  # Keep the original scheduled UTC minute on retries, never delivery time.
  input_transformer {
    input_paths    = { occurred_at = "$.time" }
    input_template = "{\"occurred_at\":<occurred_at>}"
  }
  retry_policy {
    maximum_event_age_in_seconds = 3600
    maximum_retry_attempts       = 10
  }
  dead_letter_config { arn = aws_sqs_queue.failed_ticks.arn }
  depends_on = [aws_iam_role_policy.invoke_clock, aws_sqs_queue_policy.failed_ticks]
}

resource "aws_cloudwatch_metric_alarm" "failed_ticks" {
  alarm_name          = "${local.name}-failed-ticks"
  alarm_description   = "Clock cron events exhausted delivery retries. Inspect the DLQ and replay the original minute within 48h."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.failed_ticks.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  tags                = local.tags
}
