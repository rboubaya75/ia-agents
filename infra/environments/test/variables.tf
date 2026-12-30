variable "project_name" {
  type        = string
  description = "Project name."
  default     = "wildrydes"
}

variable "environment" {
  type        = string
  description = "Environment name."
  default     = "test"
}

variable "region" {
  type        = string
  description = "AWS region."
  default     = "eu-west-3"
}

variable "enable_rag" {
  type        = bool
  description = "Enable the future RAG Knowledge Layer."
  default     = false
}

variable "cognito_invited_users" {
  type = map(object({
    email       = string
    enabled     = optional(bool, true)
    given_name  = optional(string)
    family_name = optional(string)
  }))
  description = "Invitation-only Cognito users for the test environment. Leave empty unless explicitly onboarding approved users."
  default     = {}
}

variable "agentcore_image_tag" {
  type        = string
  description = "AgentCore Runtime image tag to deploy from ECR."
  default     = "test"
}

variable "agentcore_model_id" {
  type        = string
  description = "Bedrock model or inference profile identifier for the AgentCore runtime in eu-west-3."
  default     = "eu.anthropic.claude-haiku-4-5-20251001-v1:0"
}

variable "enable_agentcore_control_plane" {
  type        = bool
  description = "Create the native AgentCore Runtime, Memory, Gateways and Gateway HTTP target. Enable only after the runtime image exists in ECR."
  default     = false
}

variable "agent_runtime_endpoint_name" {
  type        = string
  description = "AgentCore Runtime endpoint name managed by Terraform."
  default     = "default"
}

variable "agentcore_memory_event_expiry_days" {
  type        = number
  description = "Number of days after which AgentCore Memory events expire."
  default     = 30

  validation {
    condition     = var.agentcore_memory_event_expiry_days >= 7 && var.agentcore_memory_event_expiry_days <= 365
    error_message = "agentcore_memory_event_expiry_days must be between 7 and 365."
  }
}

variable "agent_runtime_ready" {
  type        = bool
  description = "Legacy fallback only. Do not use for the nominal Gateway-first path."
  default     = false
}

variable "agent_runtime_arn" {
  type        = string
  description = "Legacy fallback only. Do not use for the nominal Gateway-first path."
  default     = ""
}

variable "p0_agentcore_gateway_url" {
  type        = string
  description = "Deprecated legacy/P0 override. Do not use for the native Gateway-first path."
  default     = ""

  validation {
    condition     = var.p0_agentcore_gateway_url == "" || can(regex("^https://", var.p0_agentcore_gateway_url))
    error_message = "p0_agentcore_gateway_url must be empty or start with https://."
  }
}

# ---------------------------------------------------------------------------
# Chemin V2 : FastAPI sur Lambda — V2-ADR-021.
# ---------------------------------------------------------------------------

variable "enable_v2_api" {
  type        = bool
  description = "Provisionne le chemin V2 : fonction Lambda FastAPI, registre d'annulation, REST API et comportement /api/* de CloudFront (V2-ADR-021). Faux par defaut : l'image FastAPI doit d'abord exister."
  default     = false
}

variable "fastapi_image_tag" {
  type        = string
  description = "Tag de l'image fastapi, resolu en digest avant d'etre passe a la fonction Lambda (V2-LLD-001 §4.1). Le depot ECR est IMMUTABLE : un tag donne ne peut etre pousse qu'une fois. Utiliser le SHA Git du commit."
  default     = ""

  validation {
    condition     = !var.enable_v2_api || var.fastapi_image_tag != ""
    error_message = "fastapi_image_tag doit etre renseigne (SHA Git du commit) des lors que enable_v2_api vaut true."
  }

  validation {
    condition     = var.fastapi_image_tag != "latest"
    error_message = "latest est un tag mobile : il contredit l'immutabilite du depot ECR et le pinning par digest de V2-LLD-001 §4.1. Utiliser le SHA Git du commit."
  }
}

variable "log_retention_days" {
  type        = number
  description = "Retention des journaux de la fonction et de la passerelle V2."
  default     = 30
}

variable "sse_keepalive_seconds" {
  type        = number
  description = "Periode du signal d'activite SSE. API Gateway coupe un flux silencieux apres 5 minutes, CloudFront apres 60 s (V2-LLD-001 §7.3) ; regle 3 du garde de plan."
  default     = 15
}

variable "jwks_cache_ttl_seconds" {
  type        = number
  description = "Duree de vie du cache JWKS (V2-LLD-001 §7.1.4)."
  default     = 3600
}

variable "jwks_stale_tolerance_seconds" {
  type        = number
  description = "Tolerance d'usage d'un JWKS perime lorsque l'endpoint est injoignable. V2-ADR-020 la borne en heures, jamais en jours ; regle 5 du garde de plan."
  default     = 21600
}

variable "jwks_refresh_min_interval_seconds" {
  type        = number
  description = "Intervalle minimal entre deux rafraichissements JWKS, anti-amplification (V2-LLD-001 §7.1.4)."
  default     = 60
}

variable "logs_kms_key_arn" {
  type        = string
  description = "CMK des journaux V2. Vide = chiffrement gere par CloudWatch Logs. Sa politique doit autoriser logs.<region>.amazonaws.com."
  default     = ""
}

variable "fastapi_agentcore_runtime_arn" {
  type        = string
  description = "ARN d'un Runtime AgentCore exterieur a ce stack. Vide = celui du stack des que enable_agentcore_control_plane est vrai, sinon reponses factices."
  default     = ""
}

variable "fastapi_agent_deadline_seconds" {
  type        = number
  description = "Duree maximale d'une reponse de l'agent. Les durees maximales de la fonction et de la passerelle en decoulent. Le Runtime V1 refuse plus de 120 s."
  default     = 120
}

variable "apigw_web_acl_arn" {
  type        = string
  description = "Web ACL WAF associe au stage de la passerelle V2 (V2-ADR-016, precondition 8 de V2-LLD-001 §16.5). Vide = WAF sur CloudFront seul, risque residuel acte."
  default     = ""
}
