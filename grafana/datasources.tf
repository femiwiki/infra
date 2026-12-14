data "grafana_data_source" "prometheus" {
  name = "grafanacloud-femiwiki-prom"
}

data "grafana_data_source" "loki" {
  name = "grafanacloud-femiwiki-logs"
}

data "grafana_data_source" "usage" {
  name = "grafanacloud-usage"
}

data "grafana_data_source" "infinity" {
  name = "grafanacloud-infinity"
}

# Reads CloudWatch through Grafana Assume Role, with no stored keys
resource "grafana_data_source" "cloudwatch" {
  type = "cloudwatch"
  name = "CloudWatch"
  json_data_encoded = jsonencode({
    authType      = "grafana_assume_role"
    assumeRoleArn = data.terraform_remote_state.aws.outputs.grafana_cloudwatch_role_arn
    defaultRegion = "ap-northeast-2"
  })
}
