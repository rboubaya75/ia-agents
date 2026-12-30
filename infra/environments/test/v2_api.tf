# V2-ADR-021 — chemin V2 : CloudFront -> API Gateway -> Lambda (FastAPI) -> AgentCore Runtime.
#
# Tout depend de `enable_v2_api`, faux par defaut : le chemin V1 n'est pas touche, et rien
# n'est planifie tant que l'image FastAPI n'existe pas.

locals {
  v2_runtime_enabled = var.enable_agentcore_control_plane || var.fastapi_agentcore_runtime_arn != ""
}

# §4.1 — le tag est resolu en digest au moment du plan. La fonction ne porte donc jamais
# un tag : deux applications successives du meme tag ne peuvent pas designer deux images.
data "aws_ecr_image" "fastapi" {
  count = var.enable_v2_api ? 1 : 0

  repository_name = module.fastapi_container_repository.repository_name
  image_tag       = var.fastapi_image_tag
}

module "fastapi_lambda" {
  source = "../../modules/fastapi_lambda"
  count  = var.enable_v2_api ? 1 : 0

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  image_uri           = "${module.fastapi_container_repository.repository_url}@${one(data.aws_ecr_image.fastapi[*].image_digest)}"
  ecr_repository_name = module.fastapi_container_repository.repository_name

  agent_deadline_seconds = var.fastapi_agent_deadline_seconds
  sse_keepalive_seconds  = var.sse_keepalive_seconds

  # §7.1 — le pool V1 est reutilise : c'est le meme utilisateur qui se connecte. Les deux
  # valeurs viennent du pool declare dans ce stack, jamais du jeton recu.
  cognito_issuer                    = "https://cognito-idp.${var.region}.amazonaws.com/${module.cognito_web_auth.user_pool_id}"
  cognito_app_client_id             = module.cognito_web_auth.client_id
  jwks_cache_ttl_seconds            = var.jwks_cache_ttl_seconds
  jwks_stale_tolerance_seconds      = var.jwks_stale_tolerance_seconds
  jwks_refresh_min_interval_seconds = var.jwks_refresh_min_interval_seconds

  # Le Runtime de ce stack est utilise des qu'il existe. La variable ne sert qu'a en
  # designer un autre. Sans Runtime, le service repond de facon factice.
  runtime_enabled             = local.v2_runtime_enabled
  agentcore_runtime_arn       = var.fastapi_agentcore_runtime_arn != "" ? var.fastapi_agentcore_runtime_arn : try(aws_bedrockagentcore_agent_runtime.agent[0].agent_runtime_arn, "")
  agent_runtime_endpoint_name = var.agent_runtime_endpoint_name

  log_retention_days = var.log_retention_days
  logs_kms_key_arn   = var.logs_kms_key_arn
}

# Le secret de chemin unique n'est ni saisi ni versionné : il est tiré une fois et vit
# dans l'état Terraform, comme toute valeur générée. Le mettre dans un tfvars le ferait
# transiter par un dépôt, et Secrets Manager demanderait à CloudFront de le lire à
# l'exécution, ce qu'une origine custom ne sait pas faire — l'en-tête est statique.
resource "random_password" "origin_verify" {
  count = var.enable_v2_api ? 1 : 0

  length  = 48
  special = false
}

module "api_gateway_v2_ingress" {
  source = "../../modules/api_gateway_v2_ingress"
  count  = var.enable_v2_api ? 1 : 0

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  lambda_function_name        = module.fastapi_lambda[0].function_name
  lambda_streaming_invoke_arn = module.fastapi_lambda[0].response_streaming_invoke_arn

  # Derivee de la fonction et non reglee a part : une passerelle plus courte couperait la
  # reponse avant l'evenement terminal. Les 10 s couvrent le demarrage a froid.
  conversation_timeout_milliseconds = (module.fastapi_lambda[0].timeout_seconds + 10) * 1000

  cognito_user_pool_arn = module.cognito_web_auth.user_pool_arn
  origin_verify_secret  = one(random_password.origin_verify[*].result)

  log_retention_days = var.log_retention_days
  logs_kms_key_arn   = var.logs_kms_key_arn
  web_acl_arn        = var.apigw_web_acl_arn
}
