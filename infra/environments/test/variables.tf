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

variable "agentcore_model_id" {
  type        = string
  description = "Profil d'inference Bedrock utilise par l'agent. Le prefixe eu. garde le traitement dans l'Union europeenne. Un modele Amazon s'utilise sans formalite ; un modele Anthropic exige d'abord un formulaire dans la console Bedrock."
  default     = "eu.amazon.nova-2-lite-v1:0"

  validation {
    condition     = startswith(var.agentcore_model_id, "eu.")
    error_message = "agentcore_model_id doit designer un profil d'inference europeen (prefixe eu.) : les droits IAM de l'agent en sont deduits."
  }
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

# ---------------------------------------------------------------------------
# Plateforme : agent et service FastAPI — V2-ADR-021, V2-ADR-022.
# ---------------------------------------------------------------------------

variable "enable_platform" {
  type        = bool
  description = "Provisionne l'agent (Runtime, Memory, Gateway) et le service FastAPI qui l'appelle (V2-ADR-022). Faux par defaut : les deux images doivent d'abord exister dans ECR."
  default     = false
}

variable "agentcore_image_tag" {
  type        = string
  description = "Tag de l'image de l'agent. Le workflow le derive du contenu de deploy-agentcore : un agent inchange garde son image et n'est pas redeploye."
  default     = ""

  validation {
    condition     = !var.enable_platform || (var.agentcore_image_tag != "" && var.agentcore_image_tag != "latest")
    error_message = "agentcore_image_tag doit designer une image precise des lors que enable_platform vaut true ; latest est un tag mobile."
  }
}

variable "fastapi_image_tag" {
  type        = string
  description = "Tag de l'image fastapi, resolu en digest avant d'etre passe a la fonction Lambda (V2-LLD-001 §4.1). Le depot ECR est IMMUTABLE : un tag donne ne peut etre pousse qu'une fois. Utiliser le SHA Git du commit."
  default     = ""

  validation {
    condition     = !var.enable_platform || var.fastapi_image_tag != ""
    error_message = "fastapi_image_tag doit etre renseigne (SHA Git du commit) des lors que enable_platform vaut true."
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

variable "fastapi_agent_deadline_seconds" {
  type        = number
  description = "Duree maximale d'une reponse de l'agent. Les durees maximales de la fonction et de la passerelle en decoulent. Le Runtime refuse plus de 120 s."
  default     = 120
}

variable "apigw_web_acl_arn" {
  type        = string
  description = "Web ACL WAF associe au stage de la passerelle V2 (V2-ADR-016, precondition 8 de V2-LLD-001 §16.5). Vide = WAF sur CloudFront seul, risque residuel acte."
  default     = ""
}
