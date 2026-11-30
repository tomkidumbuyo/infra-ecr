output "rule_arns" {
  value = { for period, rule in aws_cloudwatch_event_rule.clock : period => rule.arn }
}
output "dead_letter_queue_url" { value = aws_sqs_queue.failed_ticks.url }
output "failed_tick_alarm_arn" { value = aws_cloudwatch_metric_alarm.failed_ticks.arn }
