terraform {
  required_version = ">= 1.6.0, <= 1.17.3"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # >= 6.26 required for aws_iam_outbound_web_identity_federation.
      version = ">= 6.26, <= 6.75.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.6"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.100, <= 5.16.0"
    }
  }
}
