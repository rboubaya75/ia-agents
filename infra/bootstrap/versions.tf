terraform {
  required_version = ">= 1.9.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.32"
    }
  }
}

# allowed_account_ids arrete Terraform avant tout appel si le profil AWS actif vise un
# autre compte. C'est la protection contre un apply dans l'ancien compte.
provider "aws" {
  region              = var.region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "ia-agents"
      Component = "bootstrap"
      ManagedBy = "terraform"
    }
  }
}
