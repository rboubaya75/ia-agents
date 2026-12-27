terraform {
  backend "s3" {
    bucket = "ia-agents-tfstate-8d40a4df"
    key    = "ia-agents/secure-bedrock-agentcore/test/terraform.tfstate"
    region = "eu-west-3"
  }
}
