locals {
  # Model-call routes whose POST bodies carry arbitrary prompt/completion content
  # (file paths, HTML, code, SQL). LiteLLM API-key auth is the control on these.
  waf_llm_route_paths = [
    "/v1/chat/completions",
    "/chat/completions",
    "/v1/responses",
    "/responses",
    "/v1/messages",
    "/messages",
    "/v1/messages/count_tokens",
    "/v1/completions",
    "/completions",
    "/v1/embeddings",
    "/embeddings",
  ]

  waf_llm_route_label = "ai-gateway:llm-route"

  # Managed body-inspection rules switched to COUNT in their groups. The
  # BlockBodyRulesOutsideLlmRoutes rule re-applies BLOCK on every request that
  # is not a POST to one of waf_llm_route_paths, using the labels below.
  waf_llm_body_rules = {
    common = [
      "GenericLFI_BODY",
      "CrossSiteScripting_BODY",
      "GenericRFI_BODY",
      "EC2MetaDataSSRF_BODY",
    ]
    known_bad_inputs = [
      "Log4JRCE_BODY",
      "JavaDeserializationRCE_BODY",
      "ReactJSRCE_BODY",
      "Java4Shell_BODY",
      "Ruby2Shell_MethodOverride_BODY",
    ]
    sqli = [
      "SQLi_BODY",
      "SQLiExtendedPatterns_BODY",
    ]
  }

  waf_llm_body_rule_labels = [
    "awswaf:managed:aws:core-rule-set:GenericLFI_Body",
    "awswaf:managed:aws:core-rule-set:CrossSiteScripting_Body",
    "awswaf:managed:aws:core-rule-set:GenericRFI_Body",
    "awswaf:managed:aws:core-rule-set:EC2MetaDataSSRF_Body",
    "awswaf:managed:aws:known-bad-inputs:Log4JRCE_Body",
    "awswaf:managed:aws:known-bad-inputs:JavaDeserializationRCE_Body",
    "awswaf:managed:aws:known-bad-inputs:ReactJSRCE_Body",
    "awswaf:managed:aws:known-bad-inputs:Java4Shell_Body",
    "awswaf:managed:aws:known-bad-inputs:Ruby2Shell_MethodOverride_Body",
    "awswaf:managed:aws:sql-database:SQLi_Body",
    "awswaf:managed:aws:sql-database:SQLiExtendedPatterns_Body",
  ]
}

resource "aws_wafv2_web_acl" "litellm" {
  name        = "${var.name_prefix}-litellm-waf"
  description = "Protect the public LiteLLM application load balancer."
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  rule {
    name     = "LabelLlmRoutes"
    priority = 5

    action {
      count {}
    }

    rule_label {
      name = local.waf_llm_route_label
    }

    statement {
      and_statement {
        statement {
          byte_match_statement {
            positional_constraint = "EXACTLY"
            search_string         = "POST"

            field_to_match {
              method {}
            }

            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }

        statement {
          or_statement {
            dynamic "statement" {
              for_each = local.waf_llm_route_paths

              content {
                byte_match_statement {
                  positional_constraint = "EXACTLY"
                  search_string         = statement.value

                  field_to_match {
                    uri_path {}
                  }

                  text_transformation {
                    priority = 0
                    type     = "NONE"
                  }
                }
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-llm-routes"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 10

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"

        rule_action_override {
          name = "SizeRestrictions_BODY"

          action_to_use {
            count {}
          }
        }

        dynamic "rule_action_override" {
          for_each = local.waf_llm_body_rules.common

          content {
            name = rule_action_override.value

            action_to_use {
              count {}
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-common"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 20

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"

        dynamic "rule_action_override" {
          for_each = local.waf_llm_body_rules.known_bad_inputs

          content {
            name = rule_action_override.value

            action_to_use {
              count {}
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-known-bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWSManagedRulesAmazonIpReputationList"
    priority = 30

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesAmazonIpReputationList"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-ip-reputation"
      sampled_requests_enabled   = true
    }
  }


  rule {
    name     = "AWSManagedRulesSQLiRuleSet"
    priority = 50

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesSQLiRuleSet"
        vendor_name = "AWS"

        dynamic "rule_action_override" {
          for_each = local.waf_llm_body_rules.sqli

          content {
            name = rule_action_override.value

            action_to_use {
              count {}
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-sqli"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "BlockBodyRulesOutsideLlmRoutes"
    priority = 60

    action {
      block {}
    }

    statement {
      and_statement {
        statement {
          or_statement {
            dynamic "statement" {
              for_each = local.waf_llm_body_rule_labels

              content {
                label_match_statement {
                  scope = "LABEL"
                  key   = statement.value
                }
              }
            }
          }
        }

        statement {
          not_statement {
            statement {
              label_match_statement {
                scope = "LABEL"
                key   = local.waf_llm_route_label
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-body-rules-non-llm"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "RateLimitPerIp"
    priority = 100

    action {
      block {}
    }

    statement {
      rate_based_statement {
        aggregate_key_type    = "IP"
        evaluation_window_sec = 300
        limit                 = var.waf_rate_limit_per_5_minutes
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name_prefix}-waf-rate-limit"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${var.name_prefix}-litellm-waf"
    sampled_requests_enabled   = true
  }

  tags = merge(local.common_tags, {
    Name      = "${var.name_prefix}-litellm-waf"
    ssc_cbrid = "22DH"
  })
}

resource "aws_wafv2_web_acl_association" "litellm" {
  resource_arn = aws_lb.litellm.arn
  web_acl_arn  = aws_wafv2_web_acl.litellm.arn
}