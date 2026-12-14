# Grafana Assume Role: Grafana's account may assume it only with this stack's
# external ID. IAM cannot limit metric reads to some metrics.
module "grafana_cloudwatch" {
  source          = "terraform-aws-modules/iam/aws//modules/iam-role"
  version         = "6.11.3"
  name            = "grafana-cloudwatch"
  use_name_prefix = false
  description     = "Lets the Grafana Cloud CloudWatch data source read CloudWatch metrics."
  trust_policy_permissions = {
    GrafanaAssumeRole = {
      actions    = ["sts:AssumeRole"]
      principals = [{ type = "AWS", identifiers = ["arn:aws:iam::${local.grafana_cloud.assume_role_account_id}:root"] }]
      condition = [{
        test     = "StringEquals"
        variable = "sts:ExternalId"
        values   = [local.grafana_cloud.stack_id]
      }]
    }
  }
}

resource "aws_iam_role_policy" "grafana_cloudwatch" {
  name   = "ReadCloudWatchMetrics"
  role   = module.grafana_cloudwatch.name
  policy = data.aws_iam_policy_document.grafana_cloudwatch.json
}

data "aws_iam_policy_document" "grafana_cloudwatch" {
  statement {
    actions = [
      "cloudwatch:GetMetricData",
      "cloudwatch:ListMetrics",
      "ec2:DescribeRegions",
    ]
    resources = ["*"]
  }
}
